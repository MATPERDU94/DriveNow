package pt.drivenow.utilizadores;

import java.util.LinkedHashMap;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import pt.drivenow.n8n.N8nClient;

/**
 * Ciclo de vida do cliente no SAP s20, através do n8n (diagrama 1). O cliente fica em rascunho (Business Partner
 * draft), porque o s20 não deixa ativá-lo; o backend guarda o DraftUUID para o poder alterar e apagar depois:
 * <ul>
 * <li>conta criada → evento "cliente-registado": o n8n cria o rascunho com nome, NIF, email, telemóvel, papel de
 * cliente e morada, e devolve {"draftUuid": ...};</li>
 * <li>perfil alterado → evento "cliente-atualizado": o n8n faz PATCH ao nome e atualiza NIF, email e telemóvel;</li>
 * <li>conta apagada → evento "cliente-apagado": o n8n descarta o rascunho (DELETE).</li>
 * </ul>
 * Tudo em segundo plano e sem falhar: se o n8n ou o SAP não responderem, a app continua e fica só no log.
 */
@Service
public class ClienteSapService {

    private static final Logger log = LoggerFactory.getLogger(ClienteSapService.class);

    private final N8nClient n8n;
    private final UtilizadorRepository utilizadores;

    public ClienteSapService(N8nClient n8n, UtilizadorRepository utilizadores) {
        this.n8n = n8n;
        this.utilizadores = utilizadores;
    }

    /** Conta criada: cria o rascunho no SAP e guarda o DraftUUID que o n8n devolve. */
    public void registar(long utilizadorId) {
        Utilizador u = utilizadores.findById(utilizadorId).orElse(null);
        if (u == null) {
            return;
        }
        n8n.pedir("cliente-registado", evento(u))
                .map(r -> r.get("draftUuid"))
                .filter(String.class::isInstance)
                .map(String.class::cast)
                .filter(s -> !s.isBlank())
                .ifPresentOrElse(uuid -> {
                    utilizadores.findById(utilizadorId).ifPresent(atual -> {
                        atual.setSapDraftUuid(uuid);
                        utilizadores.save(atual);
                    });
                    log.info("Cliente {} criado em rascunho no SAP (DraftUUID {})", utilizadorId, uuid);
                }, () -> log.warn("O n8n não devolveu o rascunho do SAP para o cliente {}", utilizadorId));
    }

    /** Perfil alterado: atualiza o rascunho no SAP (nome, NIF, email e telemóvel). */
    public void atualizar(long utilizadorId) {
        Utilizador u = utilizadores.findById(utilizadorId).orElse(null);
        if (u == null || u.getSapDraftUuid() == null) {
            log.info("Cliente {} sem rascunho no SAP: nada a atualizar", utilizadorId);
            return;
        }
        Map<String, Object> evento = evento(u);
        evento.put("draftUuid", u.getSapDraftUuid());
        n8n.enviar("cliente-atualizado", evento);
    }

    /** Conta apagada: descarta o rascunho no SAP. */
    public void apagar(long utilizadorId, String draftUuid) {
        if (draftUuid == null || draftUuid.isBlank()) {
            return;
        }
        Map<String, Object> evento = new LinkedHashMap<>();
        evento.put("utilizadorId", utilizadorId);
        evento.put("draftUuid", draftUuid);
        n8n.enviar("cliente-apagado", evento);
    }

    /** Dados do cliente para o n8n; o SAP separa o primeiro nome do apelido. */
    static Map<String, Object> evento(Utilizador u) {
        String nome = u.getNome().trim().replaceAll("\\s+", " ");
        int espaco = nome.indexOf(' ');
        Map<String, Object> evento = new LinkedHashMap<>();
        evento.put("utilizadorId", u.getId());
        evento.put("nome", nome);
        evento.put("primeiroNome", espaco < 0 ? nome : nome.substring(0, espaco));
        evento.put("apelido", espaco < 0 ? nome : nome.substring(espaco + 1));
        evento.put("email", u.getEmail());
        evento.put("nif", u.getNif());
        evento.put("telefone", u.getTelefone());
        return evento;
    }
}
