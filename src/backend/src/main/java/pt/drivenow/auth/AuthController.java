package pt.drivenow.auth;

import java.util.concurrent.CompletableFuture;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import pt.drivenow.faturacao.FaturacaoService;
import pt.drivenow.utilizadores.ClienteSapService;

/**
 * POST /api/auth/registar: criar conta (dados pessoais + meio de pagamento) e devolver o token.
 * POST /api/auth/login: email + password → token.
 */
@RestController
@RequestMapping("/api/auth")
public class AuthController {

    public record PedidoLogin(String email, String password) {
    }

    private final AuthService auth;
    private final FaturacaoService faturacao;
    private final ClienteSapService clienteSap;

    public AuthController(AuthService auth, FaturacaoService faturacao, ClienteSapService clienteSap) {
        this.auth = auth;
        this.faturacao = faturacao;
        this.clienteSap = clienteSap;
    }

    @PostMapping("/registar")
    @ResponseStatus(HttpStatus.CREATED)
    public AuthService.Sessao registar(@RequestBody AuthService.PedidoRegisto pedido) {
        AuthService.Sessao sessao = auth.registar(pedido);
        // Diagrama 1: criar também o cliente no Moloni (em segundo plano; se falhar, é criado na 1.ª fatura).
        long id = sessao.utilizador().id();
        CompletableFuture.runAsync(() -> faturacao.registarClienteSemFalhar(id));
        // Diagrama 1: evento "cliente registado" para o n8n, que cria o cliente (Business Partner) em rascunho no
        // SAP e devolve o DraftUUID, guardado para o perfil e o apagar da conta chegarem ao mesmo rascunho.
        CompletableFuture.runAsync(() -> clienteSap.registar(id));
        return sessao;
    }

    @PostMapping("/login")
    public AuthService.Sessao login(@RequestBody PedidoLogin pedido) {
        return auth.login(pedido.email(), pedido.password());
    }
}
