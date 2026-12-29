package pt.drivenow.utilizadores;

import java.util.List;
import java.util.concurrent.CompletableFuture;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import pt.drivenow.auth.Autenticacao;
import pt.drivenow.common.NaoEncontradoException;
import pt.drivenow.common.Nif;
import pt.drivenow.common.RegraNegocioException;
import pt.drivenow.faturacao.FaturacaoService;
import pt.drivenow.pagamentos.Cobranca;
import pt.drivenow.pagamentos.CobrancaDto;
import pt.drivenow.pagamentos.MeioPagamentoDto;
import pt.drivenow.pagamentos.PagamentoService;
import pt.drivenow.pagamentos.PedidoMeioPagamento;
import pt.drivenow.pagamentos.PosPagamento;
import pt.drivenow.reservas.EstadoReserva;
import pt.drivenow.reservas.ReservaRepository;

/**
 * O utilizador autenticado (ecrã "Perfil"):
 * GET/PUT/DELETE /api/me, PUT /api/me/pagamento, GET /api/me/cobrancas, POST /api/me/cobrancas/pagar.
 */
@RestController
@RequestMapping("/api/me")
public class UtilizadorController {

    public record PedidoDados(String nome, String email, String nif, String telefone) {
    }

    private final UtilizadorRepository utilizadores;
    private final PagamentoService pagamentos;
    private final PosPagamento posPagamento;
    private final FaturacaoService faturacao;
    private final ClienteSapService clienteSap;
    private final ReservaRepository reservas;

    public UtilizadorController(UtilizadorRepository utilizadores, PagamentoService pagamentos,
            PosPagamento posPagamento, FaturacaoService faturacao, ClienteSapService clienteSap,
            ReservaRepository reservas) {
        this.utilizadores = utilizadores;
        this.pagamentos = pagamentos;
        this.posPagamento = posPagamento;
        this.faturacao = faturacao;
        this.clienteSap = clienteSap;
        this.reservas = reservas;
    }

    @GetMapping
    public UtilizadorDto eu(@AuthenticationPrincipal Jwt jwt) {
        return dto(buscar(Autenticacao.utilizadorId(jwt)));
    }

    @PutMapping
    @Transactional
    public UtilizadorDto atualizar(@AuthenticationPrincipal Jwt jwt, @RequestBody PedidoDados p) {
        Utilizador u = buscar(Autenticacao.utilizadorId(jwt));
        if (p.nome() == null || p.nome().isBlank()) {
            throw new RegraNegocioException("Indique o nome completo");
        }
        if (p.email() == null || !p.email().trim().matches("[^@\\s]+@[^@\\s]+\\.[^@\\s]+")) {
            throw new RegraNegocioException("Email inválido");
        }
        String email = p.email().trim().toLowerCase();
        if (!email.equalsIgnoreCase(u.getEmail()) && utilizadores.existsByEmailIgnoreCase(email)) {
            throw new RegraNegocioException("Já existe uma conta com o email " + email);
        }
        if (!Nif.valido(p.nif())) {
            throw new RegraNegocioException("NIF inválido (9 dígitos com dígito de controlo correto)");
        }
        String tel = p.telefone() == null || p.telefone().isBlank() ? null : p.telefone().replaceAll("\\s", "");
        if (tel != null && !tel.matches("\\+?\\d{9,15}")) {
            throw new RegraNegocioException("Telemóvel inválido");
        }
        u.atualizarDados(p.nome().trim(), email, p.nif(), tel);
        UtilizadorDto dto = dto(utilizadores.save(u));
        // Diagrama 1: o cliente no Moloni e o rascunho no SAP (via n8n, PATCH) passam a ter os dados novos
        // (em segundo plano, depois de gravar).
        long id = u.getId();
        depoisDeGravar(() -> {
            faturacao.atualizarClienteSemFalhar(id);
            clienteSap.atualizar(id);
        });
        return dto;
    }

    /**
     * Apagar a conta: só sem reserva ativa e sem dívidas. Os dados pessoais são retirados (as viagens ficam para o
     * histórico e os documentos no Moloni, por serem de faturação) e o rascunho do cliente no SAP é descartado.
     */
    @DeleteMapping
    @Transactional
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void apagar(@AuthenticationPrincipal Jwt jwt) {
        long id = Autenticacao.utilizadorId(jwt);
        Utilizador u = buscar(id);
        if (reservas.existsByUtilizadorIdAndEstadoIn(id, List.of(EstadoReserva.RESERVADA, EstadoReserva.EM_CURSO))) {
            throw new RegraNegocioException("Termine a viagem ou cancele a reserva antes de apagar a conta");
        }
        if (pagamentos.valorEmDivida(id).signum() > 0) {
            throw new RegraNegocioException("Pague primeiro o valor em dívida, no Perfil, e depois apague a conta");
        }
        String draftUuid = u.getSapDraftUuid();
        u.apagar();
        utilizadores.save(u);
        depoisDeGravar(() -> clienteSap.apagar(id, draftUuid));
    }

    /** Corre a tarefa em segundo plano, só depois de a transação ser gravada. */
    private static void depoisDeGravar(Runnable tarefa) {
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                CompletableFuture.runAsync(tarefa);
            }
        });
    }

    /** Alterar o meio de pagamento; as dívidas pendentes são cobradas de novo de imediato. */
    @PutMapping("/pagamento")
    public UtilizadorDto alterarPagamento(@AuthenticationPrincipal Jwt jwt, @RequestBody PedidoMeioPagamento p) {
        long id = Autenticacao.utilizadorId(jwt);
        pagamentos.guardarMeio(id, p);
        List<Cobranca> pagas = pagamentos.pagarDividas(id);
        posPagamento.depoisDe(pagas);
        return dto(buscar(id));
    }

    @GetMapping("/cobrancas")
    public List<CobrancaDto> cobrancas(@AuthenticationPrincipal Jwt jwt) {
        return pagamentos.cobrancasDe(Autenticacao.utilizadorId(jwt));
    }

    /** Tentar pagar de novo as dívidas pendentes com o meio de pagamento atual. */
    @PostMapping("/cobrancas/pagar")
    public List<CobrancaDto> pagarDividas(@AuthenticationPrincipal Jwt jwt) {
        long id = Autenticacao.utilizadorId(jwt);
        List<Cobranca> pagas = pagamentos.pagarDividas(id);
        posPagamento.depoisDe(pagas);
        return pagamentos.cobrancasDe(id);
    }

    private Utilizador buscar(long id) {
        return utilizadores.findById(id).orElseThrow(() -> new NaoEncontradoException("Utilizador não existe"));
    }

    private UtilizadorDto dto(Utilizador u) {
        return UtilizadorDto.de(u, MeioPagamentoDto.de(pagamentos.meioDe(u.getId()).orElse(null)),
                pagamentos.valorEmDivida(u.getId()));
    }
}
