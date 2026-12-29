package pt.drivenow.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Ligação ao Moloni (application.yml, secção "moloni").
 *
 * @param companyId        id da empresa no Moloni (vazio: a primeira da conta)
 * @param serieId          id da série de documentos (vazio: a primeira série da empresa)
 * @param tipoDocumento    "fatura-recibo" (por omissão) ou "documento-interno" (sem valor fiscal, não precisa
 *                         da série comunicada à AT)
 * @param fecharDocumentos false: documentos em rascunho (sem PDF); true: finalizados, com PDF
 * @param iva              taxa de IVA (%) incluída nos preços do tarifário
 */
@ConfigurationProperties(prefix = "moloni")
public record MoloniProperties(
        String clientId,
        String clientSecret,
        String username,
        String password,
        Long companyId,
        Long serieId,
        String tipoDocumento,
        boolean fecharDocumentos,
        double iva) {

    public static final String FATURA_RECIBO = "fatura-recibo";
    public static final String DOCUMENTO_INTERNO = "documento-interno";

    /** true se o tipo configurado é o documento interno; um valor desconhecido dá erro claro. */
    public boolean documentoInterno() {
        if (tipoDocumento == null || tipoDocumento.isBlank() || FATURA_RECIBO.equalsIgnoreCase(tipoDocumento.trim())) {
            return false;
        }
        if (DOCUMENTO_INTERNO.equalsIgnoreCase(tipoDocumento.trim())) {
            return true;
        }
        throw new IllegalStateException("MOLONI_TIPO_DOCUMENTO inválido: \"" + tipoDocumento
                + "\" (usar " + FATURA_RECIBO + " ou " + DOCUMENTO_INTERNO + ")");
    }
}
