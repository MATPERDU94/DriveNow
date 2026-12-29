package pt.drivenow.utilizadores;

import java.time.Instant;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "utilizador")
public class Utilizador {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String nome;

    @Column(nullable = false, unique = true)
    private String email;

    private String nif;

    private String telefone;

    /** Password guardada com BCrypt (nunca em texto). */
    private String passwordHash;

    private Instant termosAceitesEm;

    /** Id do Business Partner no SAP (preenchido pelo SapClient). */
    private String sapBusinessPartnerId;

    /** Id do cliente no Moloni (preenchido pelo MoloniClient). */
    private Long moloniClienteId;

    /** DraftUUID do cliente em rascunho no SAP s20 (devolvido pelo n8n ao criar a conta). */
    @Column(length = 36)
    private String sapDraftUuid;

    /** Data em que a conta foi apagada (os dados pessoais são retirados; as viagens ficam para o histórico). */
    private Instant apagadaEm;

    @Column(nullable = false)
    private Instant criadoEm = Instant.now();

    protected Utilizador() {
    }

    public Utilizador(String nome, String email, String nif, String telefone) {
        this.nome = nome;
        this.email = email;
        this.nif = nif;
        this.telefone = telefone;
    }

    public void definirPassword(String hash) {
        this.passwordHash = hash;
    }

    public void aceitarTermos() {
        this.termosAceitesEm = Instant.now();
    }

    /** Atualiza os dados pessoais; se o NIF mudar, o cliente no Moloni é criado de novo. */
    public void atualizarDados(String nome, String email, String nif, String telefone) {
        if (nif != null && !nif.equals(this.nif)) {
            this.moloniClienteId = null;
        }
        this.nome = nome;
        this.email = email;
        this.nif = nif;
        this.telefone = telefone;
    }

    /**
     * Apagar a conta: retira os dados pessoais e impede novos inícios de sessão. As viagens e os documentos
     * no Moloni ficam, porque são registos de faturação.
     */
    public void apagar() {
        this.nome = "Conta apagada";
        this.email = "apagada-" + id + "@drivenow.invalid";
        this.nif = null;
        this.telefone = null;
        this.passwordHash = null;
        this.sapDraftUuid = null;
        this.apagadaEm = Instant.now();
    }

    public Long getId() { return id; }
    public String getNome() { return nome; }
    public String getEmail() { return email; }
    public String getNif() { return nif; }
    public String getTelefone() { return telefone; }
    public String getPasswordHash() { return passwordHash; }
    public Instant getTermosAceitesEm() { return termosAceitesEm; }
    public String getSapBusinessPartnerId() { return sapBusinessPartnerId; }
    public Long getMoloniClienteId() { return moloniClienteId; }
    public String getSapDraftUuid() { return sapDraftUuid; }
    public Instant getApagadaEm() { return apagadaEm; }
    public Instant getCriadoEm() { return criadoEm; }

    public void setSapBusinessPartnerId(String sapBusinessPartnerId) { this.sapBusinessPartnerId = sapBusinessPartnerId; }
    public void setMoloniClienteId(Long moloniClienteId) { this.moloniClienteId = moloniClienteId; }
    public void setSapDraftUuid(String sapDraftUuid) { this.sapDraftUuid = sapDraftUuid; }
}
