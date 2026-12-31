import logging

from odoo import api, models

_logger = logging.getLogger(__name__)


class ProductTemplate(models.Model):
    _inherit = 'product.template'

    @api.model
    def _drivenow_iva_pecas(self):
        """Corre em cada atualização do módulo: dá o IVA de 23 % (compras) às peças que ainda não têm imposto.

        Com o plano de contas português do Odoo, o imposto de compra a 23 % chama-se "23%".
        Se a base de dados não tiver nenhum imposto de compra a 23 %, não muda nada e deixa um aviso no log.
        """
        categoria = self.env.ref('drivenow_oficina.categoria_pecas', raise_if_not_found=False)
        if not categoria:
            return
        pecas = self.search([('categ_id', '=', categoria.id), ('supplier_taxes_id', '=', False)])
        if not pecas:
            return
        empresa = self.env.company
        iva = self.env['account.tax'].search([
            ('company_id', '=', empresa.id),
            ('type_tax_use', '=', 'purchase'),
            ('amount_type', '=', 'percent'),
            ('amount', '=', 23),
        ], order='sequence, id', limit=1)
        if not iva:
            _logger.warning('DriveNow: não há imposto de compra a 23 %% na empresa %s; as peças ficam sem IVA. '
                            'Instale o plano de contas português (Faturação -> Configuração).', empresa.name)
            return
        pecas.write({'supplier_taxes_id': [(6, 0, iva.ids)]})
        _logger.info('DriveNow: IVA %s nas compras de %d peças', iva.name, len(pecas))
