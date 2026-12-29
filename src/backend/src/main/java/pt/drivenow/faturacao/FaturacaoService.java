package pt.drivenow.faturacao;

import static pt.drivenow.moloni.MoloniClient.params;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import com.fasterxml.jackson.databind.JsonNode;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import pt.drivenow.common.NaoEncontradoException;
import pt.drivenow.common.Nif;
import pt.drivenow.common.RegraNegocioException;
import pt.drivenow.moloni.MoloniClient;
import pt.drivenow.moloni.MoloniException;
import pt.drivenow.relatos.Relato;
import pt.drivenow.relatos.RelatoDano;
import pt.drivenow.relatos.RelatoRepository;
import pt.drivenow.relatos.TipoRelato;
import pt.drivenow.reservas.EstadoFatura;
import pt.drivenow.reservas.EstadoReserva;
import pt.drivenow.reservas.Reserva;
import pt.drivenow.reservas.ReservaDto;
import pt.drivenow.reservas.ReservaRepository;
import pt.drivenow.utilizadores.Utilizador;
import pt.drivenow.utilizadores.UtilizadorRepository;

/**
 * Emite no Moloni o documento de uma viagem terminada:
 * taxa de entrada + minutos de viagem + km percorridos + uma linha por penalização de dano.
 *
 * O tipo de documento é configurável (MOLONI_TIPO_DOCUMENTO): fatura-recibo, que exige a série
 * comunicada à AT, ou documento interno, sem valor fiscal, que o Moloni aceita mesmo sem essa comunicação.
 * Os preços do tarifário incluem IVA; no Moloni as linhas levam o preço sem IVA.
 * Os artigos têm de existir no Moloni com as referências DN-TAXA, DN-MIN, DN-KM e DN-DANO.
 */
@Service
public class FaturacaoService {

    private static final Logger log = LoggerFactory.getLogger(FaturacaoService.class);

    static final String REF_TAXA = "DN-TAXA";
    static final String REF_MINUTO = "DN-MIN";
    static final String REF_KM = "DN-KM";
    static final String REF_DANO = "DN-DANO";
    /** NIF genérico de "consumidor final", usado quando o cliente não indicou NIF. */
    static final String NIF_CONSUMIDOR_FINAL = "999999990";
    private static final ZoneId LISBOA = ZoneId.of("Europe/Lisbon");

    private record Artigo(long id, String nome, List<Long> impostos) { }

    private final MoloniClient moloni;
    private final ReservaRepository reservas;
    private final RelatoRepository relatos;
    private final UtilizadorRepository utilizadores;

    // Configuração da conta Moloni, lida uma vez e guardada em memória.
    private Long empresaId;
    private Long serieId;
    private Long vencimentoId;
    private Long metodoPagamentoId;
    private final Map<String, Artigo> artigos = new HashMap<>();

    public FaturacaoService(MoloniClient moloni, ReservaRepository reservas, RelatoRepository relatos,
            UtilizadorRepository utilizadores) {
        this.moloni = moloni;
        this.reservas = reservas;
        this.relatos = relatos;
        this.utilizadores = utilizadores;
    }

    /** Emite a fatura; em caso de erro, regista-o na reserva e lança a exceção. */
    public ReservaDto faturar(long reservaId) {
        Reserva r = reservas.comUtilizador(reservaId)
                .orElseThrow(() -> new NaoEncontradoException("Reserva " + reservaId + " não existe"));
        if (r.getEstado() != EstadoReserva.CONCLUIDA && r.getEstado() != EstadoReserva.CANCELADA) {
            throw new RegraNegocioException("Só se faturam viagens concluídas ou canceladas (estado atual: "
                    + r.getEstado() + ")");
        }
        if (r.getEstadoFatura() == EstadoFatura.RASCUNHO || r.getEstadoFatura() == EstadoFatura.EMITIDA) {
            return ReservaDto.de(r);
        }
        try {
            emitir(r);
        } catch (RuntimeException e) {
            r.faturaFalhou(e.getMessage());
            reservas.save(r);
            throw e;
        }
        reservas.save(r);
        return ReservaDto.de(r);
    }

    /** Diagrama 1: ao criar conta, cria também o cliente no Moloni. Se falhar, é criado na primeira fatura. */
    /**
     * Diagrama 1 (perfil): depois de o utilizador mudar os dados no perfil, atualiza no Moloni o nome, o email e o
     * telefone do cliente. Se o NIF mudou, a ligação ao cliente antigo já foi limpa e é usado (ou criado) o cliente
     * do NIF novo. O cliente "Consumidor final" é partilhado e nunca é alterado. Não falha: um erro fica só no log.
     */
    public void atualizarClienteSemFalhar(long utilizadorId) {
        try {
            Utilizador u = utilizadores.findById(utilizadorId).orElse(null);
            if (u == null) {
                return;
            }
            synchronized (this) {
                carregarConfiguracao();
                long id = garantirCliente(u);
                JsonNode atual = moloni.call("customers/getOne", params("company_id", empresaId, "customer_id", id));
                String nif = atual.path("vat").asText("");
                if (nif.isBlank() || NIF_CONSUMIDOR_FINAL.equals(nif)) {
                    log.info("Utilizador {} faturado como consumidor final: cliente do Moloni não alterado", utilizadorId);
                    return;
                }
                String codigoPostal = atual.path("zip_code").asText("");
                moloni.insert("customers/update", params(
                        "company_id", empresaId,
                        "customer_id", id,
                        "vat", nif,
                        "number", atual.path("number").asText("DN" + u.getId()),
                        "name", u.getNome(),
                        "language_id", atual.path("language_id").asLong(1),
                        "address", atual.path("address").asText("Desconhecida"),
                        "zip_code", codigoPostal.isBlank() ? null : codigoPostal,
                        "city", atual.path("city").asText("Guimarães"),
                        "country_id", atual.path("country_id").asLong(1),
                        "email", u.getEmail(),
                        "phone", u.getTelefone(),
                        "maturity_date_id", atual.path("maturity_date_id").asLong(vencimentoId),
                        "payment_method_id", atual.path("payment_method_id").asLong(metodoPagamentoId),
                        "salesman_id", atual.path("salesman_id").asLong(0),
                        "payment_day", atual.path("payment_day").asLong(0),
                        "discount", atual.path("discount").asDouble(0),
                        "credit_limit", atual.path("credit_limit").asDouble(0),
                        "delivery_method_id", atual.path("delivery_method_id").asLong(0)));
                log.info("Cliente {} atualizado no Moloni com os dados do perfil do utilizador {}", id, utilizadorId);
            }
        } catch (RuntimeException e) {
            log.warn("Cliente do utilizador {} não atualizado no Moloni: {}", utilizadorId, e.getMessage());
        }
    }

    public void registarClienteSemFalhar(long utilizadorId) {
        try {
            Utilizador u = utilizadores.findById(utilizadorId).orElse(null);
            if (u == null || u.getMoloniClienteId() != null) {
                return;
            }
            synchronized (this) {
                carregarConfiguracao();
                garantirCliente(u);
            }
        } catch (RuntimeException e) {
            log.warn("Cliente {} não criado no Moloni: {}", utilizadorId, e.getMessage());
        }
    }

    /** Usado no fim da viagem: se a faturação falhar, a viagem termina na mesma. */
    public void faturarSemFalhar(long reservaId) {
        try {
            faturar(reservaId);
        } catch (RuntimeException e) {
            log.warn("Fatura da reserva {} não emitida: {}", reservaId, e.getMessage());
        }
    }

    /**
     * Penalizações cobradas ao condutor anterior (danos reportados no relato de início):
     * uma fatura-recibo à parte para esse cliente (diagrama 4).
     */
    public void faturarPenalizacoes(long relatoId) {
        Relato relato = relatos.comDanosPorId(relatoId)
                .orElseThrow(() -> new NaoEncontradoException("Relato " + relatoId + " não existe"));
        List<RelatoDano> porFaturar = relato.getDanos().stream()
                .filter(d -> d.temPenalizacao() && d.getReservaResponsavelId() != null)
                .filter(d -> d.getEstadoFatura() == null || d.getEstadoFatura() == EstadoFatura.ERRO
                        || d.getEstadoFatura() == EstadoFatura.PENDENTE)
                .toList();
        if (porFaturar.isEmpty()) {
            return;
        }
        long responsavelId = porFaturar.get(0).getReservaResponsavelId();
        Reserva responsavel = reservas.comUtilizador(responsavelId)
                .orElseThrow(() -> new NaoEncontradoException("Reserva " + responsavelId + " não existe"));
        try {
            Documento doc;
            synchronized (this) {
                carregarConfiguracao();
                double iva = moloni.config().iva();
                List<Map<String, Object>> linhas = new ArrayList<>();
                for (RelatoDano d : porFaturar) {
                    linhas.add(linha(artigo(REF_DANO), "Penalização: " + d.getNomeTipo() + " - "
                            + responsavel.getMatricula() + " (reportado na viagem seguinte)", 1, d.getPenalizacao(), iva));
                }
                doc = emitirDocumento(responsavel.getUtilizador(), linhas,
                        "DriveNow penalização reserva #" + responsavel.getId());
            }
            porFaturar.forEach(d -> d.faturaCriada(doc.id(), doc.finalizado()));
        } catch (RuntimeException e) {
            porFaturar.forEach(d -> d.faturaFalhou(e.getMessage()));
            relatos.save(relato);
            throw e;
        }
        relatos.save(relato);
    }

    public void faturarPenalizacoesSemFalhar(long relatoId) {
        try {
            faturarPenalizacoes(relatoId);
        } catch (RuntimeException e) {
            log.warn("Fatura das penalizações do relato {} não emitida: {}", relatoId, e.getMessage());
        }
    }

    /**
     * @param tipo   "FR" (fatura-recibo) ou "DI" (documento interno)
     * @param numero série e número como o Moloni os mostra, ex.: "M/2" (null se não foi possível lê-los)
     */
    private record Documento(long id, boolean finalizado, String pdf, String tipo, String numero) { }

    private synchronized void emitir(Reserva r) {
        carregarConfiguracao();
        double iva = moloni.config().iva();

        List<Map<String, Object>> linhas = new ArrayList<>();
        if (r.getTaxaEntrada() != null && r.getTaxaEntrada().signum() > 0) {
            linhas.add(linha(artigo(REF_TAXA), "Taxa de entrada - " + r.getMatricula(), 1, r.getTaxaEntrada(), iva));
        }
        String descricao = (r.getEstado() == EstadoReserva.CANCELADA ? "Reserva cancelada " : "Viagem ")
                + r.getMatricula() + " (" + r.getMinutos() + " min)";
        linhas.add(linha(artigo(REF_MINUTO), descricao,
                r.getMinutos() == null ? 0 : r.getMinutos(), r.getPrecoMinuto(), iva));
        if (r.getValorKm() != null && r.getValorKm().signum() > 0) {
            // Uma linha com o valor total dos km (os km podem ter casas decimais).
            linhas.add(linha(artigo(REF_KM), "Km percorridos " + r.getMatricula() + " (" + formatarKm(r.getKmViagem())
                    + " km x " + r.getPrecoKm().toPlainString().replace('.', ',') + " €)", 1, r.getValorKm(), iva));
        }
        Relato fim = relatos.comDanos(r.getId(), TipoRelato.FIM).orElse(null);
        if (fim != null) {
            for (RelatoDano d : fim.getDanos()) {
                if (d.temPenalizacao()) {
                    linhas.add(linha(artigo(REF_DANO), "Penalização: " + d.getNomeTipo(), 1, d.getPenalizacao(), iva));
                }
            }
        }
        Documento doc = emitirDocumento(r.getUtilizador(), linhas, "DriveNow reserva #" + r.getId());
        r.faturaCriada(doc.id(), doc.finalizado(), doc.pdf(), doc.tipo(), doc.numero());
    }

    private Documento emitirDocumento(Utilizador cliente, List<Map<String, Object>> linhas, String referencia) {
        long clienteId = garantirCliente(cliente);
        boolean fechar = moloni.config().fecharDocumentos();
        boolean interno = moloni.config().documentoInterno();
        String hoje = LocalDate.now(LISBOA).toString();
        // O documento interno não tem o campo our_reference: a referência vai nas notas.
        JsonNode criado = moloni.insert(interno ? "internalDocuments/insert" : "invoiceReceipts/insert", params(
                "company_id", empresaId,
                "date", hoje,
                "expiration_date", hoje,
                "document_set_id", serieId,
                "customer_id", clienteId,
                interno ? "notes" : "our_reference", referencia,
                "products", linhas,
                "status", fechar ? 1 : 0));
        long documentoId = criado.path("document_id").asLong();
        String pdf = null;
        String numero = null;
        if (fechar) {
            JsonNode link = moloni.call("documents/getPDFLink", params("company_id", empresaId, "document_id", documentoId));
            pdf = link.path("url").asText(null);
            numero = lerNumero(interno ? "internalDocuments/getOne" : "invoiceReceipts/getOne", documentoId);
        }
        log.info("{} {} ({}) criado no Moloni ({}): {}", interno ? "Documento interno" : "Fatura-recibo",
                numero != null ? numero : "sem número", documentoId, fechar ? "finalizado" : "rascunho", referencia);
        return new Documento(documentoId, fechar, pdf, interno ? "DI" : "FR", numero);
    }

    /**
     * Série e número do documento como aparecem no PDF do Moloni (ex.: "M/2" ou "M2026/316").
     * Devolve null se o Moloni não os devolver; o documento fica emitido na mesma.
     */
    private String lerNumero(String endpoint, long documentoId) {
        try {
            JsonNode d = moloni.call(endpoint, params("company_id", empresaId, "document_id", documentoId));
            long numero = d.path("number").asLong(0);
            String serie = d.path("document_set").path("name").asText("");
            if (serie.isBlank()) {
                serie = d.path("document_set_name").asText("");
            }
            if (numero <= 0) {
                return null;
            }
            return serie.isBlank() ? String.valueOf(numero) : serie + "/" + numero;
        } catch (RuntimeException e) {
            log.warn("Não foi possível ler o número do documento {} no Moloni: {}", documentoId, e.getMessage());
            return null;
        }
    }

    private Map<String, Object> linha(Artigo a, String nome, long qtd, BigDecimal precoComIva, double iva) {
        BigDecimal semIva = precoComIva == null ? BigDecimal.ZERO
                : precoComIva.divide(BigDecimal.valueOf(1 + iva / 100), 4, RoundingMode.HALF_UP);
        List<Map<String, Object>> impostos = a.impostos().stream()
                .map(id -> (Map<String, Object>) new HashMap<String, Object>(Map.of("tax_id", id)))
                .toList();
        Map<String, Object> l = new HashMap<>();
        l.put("product_id", a.id());
        l.put("name", nome);
        l.put("qty", qtd);
        l.put("price", semIva);
        l.put("taxes", impostos);
        return l;
    }

    private long garantirCliente(Utilizador u) {
        if (u.getMoloniClienteId() != null) {
            return u.getMoloniClienteId();
        }
        long id;
        if (Nif.valido(u.getNif())) {
            try {
                id = obterOuCriarCliente(u, u.getNif(), u.getNome());
            } catch (MoloniException e) {
                if (!e.getMessage().contains("vat")) {
                    throw e;
                }
                log.warn("O Moloni recusou o NIF {}; a faturar como consumidor final", u.getNif());
                id = obterOuCriarCliente(u, NIF_CONSUMIDOR_FINAL, "Consumidor final");
            }
        } else {
            id = obterOuCriarCliente(u, NIF_CONSUMIDOR_FINAL, "Consumidor final");
        }
        u.setMoloniClienteId(id);
        utilizadores.save(u);
        return id;
    }

    private long obterOuCriarCliente(Utilizador u, String nif, String nome) {
        JsonNode existentes = moloni.call("customers/getByVat", params("company_id", empresaId, "vat", nif));
        if (existentes.isArray() && !existentes.isEmpty()) {
            return existentes.get(0).path("customer_id").asLong();
        }
        String numero = moloni.call("customers/getNextNumber", params("company_id", empresaId))
                .path("number").asText("DN" + u.getId());
        JsonNode criado = moloni.insert("customers/insert", params(
                "company_id", empresaId,
                "vat", nif,
                "number", numero,
                "name", nome,
                "language_id", 1,
                "address", "Desconhecida",
                "city", "Guimarães",
                "country_id", 1,
                "email", NIF_CONSUMIDOR_FINAL.equals(nif) ? null : u.getEmail(),
                "phone", NIF_CONSUMIDOR_FINAL.equals(nif) ? null : u.getTelefone(),
                "maturity_date_id", vencimentoId,
                "payment_method_id", metodoPagamentoId,
                "salesman_id", 0,
                "payment_day", 0,
                "discount", 0,
                "credit_limit", 0,
                "delivery_method_id", 0));
        return criado.path("customer_id").asLong();
    }

    private void carregarConfiguracao() {
        if (empresaId == null) {
            empresaId = moloni.config().companyId() != null
                    ? moloni.config().companyId()
                    : primeiroId(moloni.call("companies/getAll", Map.of()), "company_id", "empresa");
        }
        if (serieId == null) {
            serieId = moloni.config().serieId() != null
                    ? moloni.config().serieId()
                    : primeiroId(moloni.call("documentSets/getAll", params("company_id", empresaId)),
                            "document_set_id", "série de documentos");
        }
        if (vencimentoId == null) {
            vencimentoId = primeiroId(moloni.call("maturityDates/getAll", params("company_id", empresaId)),
                    "maturity_date_id", "prazo de vencimento");
        }
        if (metodoPagamentoId == null) {
            metodoPagamentoId = primeiroId(moloni.call("paymentMethods/getAll", params("company_id", empresaId)),
                    "payment_method_id", "método de pagamento");
        }
    }

    private Artigo artigo(String referencia) {
        Artigo a = artigos.get(referencia);
        if (a != null) {
            return a;
        }
        JsonNode lista = moloni.call("products/getByReference", params("company_id", empresaId, "reference", referencia));
        if (!lista.isArray() || lista.isEmpty()) {
            throw new MoloniException("Falta criar no Moloni o artigo com a referência " + referencia
                    + " (Tabelas → Artigos, tipo Serviço, IVA " + (int) moloni.config().iva() + "%)");
        }
        JsonNode p = lista.get(0);
        List<Long> impostos = new ArrayList<>();
        for (JsonNode t : p.path("taxes")) {
            if (t.hasNonNull("tax_id")) {
                impostos.add(t.get("tax_id").asLong());
            }
        }
        if (impostos.isEmpty()) {
            throw new MoloniException("O artigo " + referencia + " no Moloni não tem IVA definido");
        }
        a = new Artigo(p.path("product_id").asLong(), p.path("name").asText(), impostos);
        artigos.put(referencia, a);
        return a;
    }

    private static String formatarKm(Double km) {
        if (km == null) {
            return "0";
        }
        return km == Math.rint(km) ? String.valueOf(km.longValue()) : String.valueOf(km).replace('.', ',');
    }

    private static long primeiroId(JsonNode lista, String campo, String descricao) {
        if (!lista.isArray() || lista.isEmpty() || !lista.get(0).hasNonNull(campo)) {
            throw new MoloniException("Não foi encontrado(a) nenhum(a) " + descricao + " na conta Moloni: " + lista);
        }
        return lista.get(0).get(campo).asLong();
    }
}
