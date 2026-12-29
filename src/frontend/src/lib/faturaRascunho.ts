import type { Reserva, Utilizador } from '../api/types';
import { data, euro, hora, kmViagem, semIva } from './format';

/** Dados do cliente que aparecem no documento. */
export type ClienteFatura = Pick<Utilizador, 'nome' | 'nif' | 'email'>;

const escapar = (s: string | number | null | undefined) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** Linhas da fatura, iguais às que o backend envia ao Moloni (FaturacaoService.emitir). */
function linhas(r: Reserva): [string, number][] {
  const minutos = r.minutos ?? r.minutosDecorridos ?? 0;
  const cancelada = r.estado === 'CANCELADA';
  const out: [string, number][] = [];
  if (r.taxaEntrada > 0) out.push([`Taxa de entrada - ${r.matricula}`, r.taxaEntrada]);
  out.push([
    `${cancelada ? 'Reserva cancelada' : 'Viagem'} ${r.matricula} (${minutos} min x ${euro(r.precoMinuto)})`,
    r.valorViagem ?? Math.round(minutos * r.precoMinuto * 100) / 100,
  ]);
  if (r.valorKm && r.valorKm > 0) {
    out.push([`Km percorridos ${r.matricula} (${kmViagem(r.kmViagem)} x ${euro(r.precoKm)})`, r.valorKm]);
  }
  if (r.totalPenalizacoes && r.totalPenalizacoes > 0) out.push(['Penalizações por danos', r.totalPenalizacoes]);
  return out;
}

/** Página HTML do rascunho da fatura-recibo (para ver e guardar em PDF com Ctrl+P). */
export function htmlRascunhoFatura(r: Reserva, modelo: string, cliente?: ClienteFatura | null): string {
  const ls = linhas(r);
  const total = r.total ?? ls.reduce((s, [, v]) => s + v, 0);
  const base = semIva(total);
  const iva = Math.round((total - base) * 100) / 100;
  const quando = r.fimViagem ?? r.criadaEm;
  const nomeDoc = r.faturaTipo === 'DI' ? 'documento interno' : 'fatura-recibo';
  const titulo = `Rascunho de ${nomeDoc}${r.moloniDocumentoId ? ` (Moloni ${r.moloniDocumentoId})` : ''}`;

  return `<!doctype html><html lang="pt-PT"><head><meta charset="utf-8"><title>${escapar(titulo)}</title>
<style>
*{box-sizing:border-box}
body{font-family:system-ui,-apple-system,"Segoe UI",sans-serif;color:#16233f;max-width:760px;margin:32px auto;padding:0 24px;position:relative}
h1{font-size:26px;margin:0}
.muted{color:#5b667a;font-size:14px}
.top{display:flex;justify-content:space-between;align-items:flex-start;gap:24px;border-bottom:3px solid #16233f;padding-bottom:16px;margin-bottom:20px}
.doc{text-align:right}
.selo{display:inline-block;margin-top:6px;padding:4px 10px;border:2px solid #b42318;color:#b42318;border-radius:6px;font-weight:800;letter-spacing:.08em;font-size:13px}
.aviso{margin:0 0 20px;padding:12px 14px;background:#fdf1d2;color:#6b4a00;border-radius:10px;font-size:14px;line-height:1.45}
table{width:100%;border-collapse:collapse;margin-top:12px}
td,th{padding:10px 0;border-bottom:1px solid #e3e8ef;text-align:left;vertical-align:top}
th{font-size:13px;color:#5b667a;font-weight:600}
td:last-child,th:last-child{text-align:right;white-space:nowrap;padding-left:16px}
.tot td{font-weight:800;font-size:18px;border:0;padding-top:14px}
.marca{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;pointer-events:none;z-index:-1}
.marca span{transform:rotate(-30deg);font-size:120px;font-weight:900;color:rgba(180,35,24,.08);letter-spacing:.1em}
.acoes{margin-top:24px;display:flex;gap:12px;align-items:center;flex-wrap:wrap}
button{font:inherit;font-weight:700;padding:10px 18px;border-radius:10px;border:0;background:#16233f;color:#fff;cursor:pointer}
@media print{.acoes{display:none}body{margin:0 auto}}
</style></head><body>
<div class="marca" aria-hidden="true"><span>RASCUNHO</span></div>
<div class="top">
  <div><h1>DriveNow</h1><div class="muted">Carros elétricos partilhados | Guimarães</div></div>
  <div class="doc">
    <b>${r.faturaTipo === 'DI' ? 'Documento interno' : 'Fatura-recibo'} (rascunho)</b>
    <div class="muted">${r.moloniDocumentoId ? `Rascunho no Moloni: documento ${escapar(r.moloniDocumentoId)}` : 'Rascunho no Moloni'}</div>
    <div class="muted">${escapar(data(quando))} | ${escapar(hora(quando))}</div>
    <div class="selo">SEM VALIDADE FISCAL</div>
  </div>
</div>
<p class="aviso">Este documento é um <b>rascunho</b> do ${escapar(nomeDoc)} criado no Moloni para esta viagem. ${
  r.faturaTipo === 'DI'
    ? 'Um documento interno não tem valor fiscal.'
    : 'Ainda não tem número fiscal nem validade: a fatura definitiva só pode ser emitida depois de a série de documentos estar comunicada à AT.'
}</p>
<p><b>${escapar(cliente?.nome ?? r.utilizadorNome)}</b><br>
<span class="muted">NIF ${escapar(cliente?.nif ?? '-')}${cliente?.email ? ` | ${escapar(cliente.email)}` : ''}</span></p>
<p class="muted">Reserva nº ${escapar(r.id)} | ${escapar(modelo)} | ${escapar(r.matricula)}</p>
<table><thead><tr><th>Descrição</th><th>Valor (IVA incluído)</th></tr></thead><tbody>
${ls.map(([d, v]) => `<tr><td>${escapar(d)}</td><td>${escapar(euro(v))}</td></tr>`).join('\n')}
<tr><td class="muted">Valor sem IVA</td><td class="muted">${escapar(euro(base))}</td></tr>
<tr><td class="muted">IVA (23%)</td><td class="muted">${escapar(euro(iva))}</td></tr>
<tr class="tot"><td>Total</td><td>${escapar(euro(total))}</td></tr>
</tbody></table>
${r.pagamentoDescricao ? `<p class="muted">Pagamento: ${escapar(r.pagamentoDescricao)}.</p>` : ''}
<div class="acoes"><button onclick="window.print()">Guardar em PDF</button>
<span class="muted">No quadro de impressão, escolha "Guardar como PDF".</span></div>
</body></html>`;
}

/** Abre o rascunho num separador novo. */
export function abrirRascunhoFatura(r: Reserva, modelo: string, cliente?: ClienteFatura | null) {
  const url = URL.createObjectURL(new Blob([htmlRascunhoFatura(r, modelo, cliente)], { type: 'text/html' }));
  window.open(url, '_blank');
  window.setTimeout(() => URL.revokeObjectURL(url), 60000);
}
