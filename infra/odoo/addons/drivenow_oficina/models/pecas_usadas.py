"""Peças usadas nas ordens da oficina (diagrama 7, parte 2 - saídas).

As ordens de revisão (diagrama 6) e as reparações de danos (diagrama 4b) são serviços da Frota
(fleet.vehicle.log.services). A oficina regista no separador "Peças usadas" as peças que gastou.
Quando a ordem passa a "Concluído", o Odoo cria e valida sozinho a saída do armazém
(Consumo na oficina, OFI/CON/...), com a matrícula do carro no documento de origem.
Se alguma peça ficar abaixo do mínimo, a regra de mínimo e máximo cria o pedido de cotação.
"""
from collections import defaultdict

from markupsafe import Markup

from odoo import api, fields, models
from odoo.exceptions import UserError
from odoo.tools import float_compare


def _dominio_pecas(model):
    categoria = model.env.ref('drivenow_oficina.categoria_pecas', raise_if_not_found=False)
    if categoria:
        return [('categ_id', '=', categoria.id)]
    return [('is_storable', '=', True)]


class DrivenowPecaUsada(models.Model):
    _name = 'drivenow.peca.usada'
    _description = 'Peça usada numa ordem da oficina'
    _order = 'service_id, id'

    service_id = fields.Many2one('fleet.vehicle.log.services', 'Ordem', required=True, ondelete='cascade', index=True)
    product_id = fields.Many2one('product.product', 'Peça', required=True, domain=_dominio_pecas)
    quantity = fields.Float('Quantidade', default=1.0, digits='Product Unit', required=True)
    uom_id = fields.Many2one(related='product_id.uom_id', string='Unidade')
    qty_available = fields.Float(related='product_id.qty_available', string='Em stock')
    currency_id = fields.Many2one(related='service_id.currency_id')
    custo = fields.Monetary('Custo', compute='_compute_custo', currency_field='currency_id',
                            help='Quantidade x custo da peça (preço de compra).')

    _quantidade_positiva = models.Constraint('CHECK(quantity > 0)', 'A quantidade de cada peça tem de ser maior do que zero.')

    @api.depends('quantity', 'product_id.standard_price')
    def _compute_custo(self):
        for linha in self:
            linha.custo = linha.quantity * linha.product_id.standard_price


class FleetVehicleLogServices(models.Model):
    _inherit = 'fleet.vehicle.log.services'

    peca_ids = fields.One2many('drivenow.peca.usada', 'service_id', 'Peças usadas', copy=True)
    picking_id = fields.Many2one('stock.picking', 'Saída de peças', readonly=True, copy=False,
                                 help='Saída do armazém da oficina criada quando a ordem foi concluída.')
    custo_pecas = fields.Monetary('Custo das peças', compute='_compute_custo_pecas', currency_field='currency_id')

    @api.depends('peca_ids.custo')
    def _compute_custo_pecas(self):
        for s in self:
            s.custo_pecas = sum(s.peca_ids.mapped('custo'))

    @api.model_create_multi
    def create(self, vals_list):
        registos = super().create(vals_list)
        registos._drivenow_dar_saida_pecas()
        return registos

    def write(self, vals):
        res = super().write(vals)
        if vals.get('state') == 'done' or ('peca_ids' in vals and any(s.state == 'done' for s in self)):
            self._drivenow_dar_saida_pecas()
        return res

    def _drivenow_origem(self):
        self.ensure_one()
        carro = self.vehicle_id.license_plate or self.vehicle_id.name or ''
        return f'{self.service_type_id.name or "Ordem"} | {carro} | ordem {self.id}'

    def _drivenow_dar_saida_pecas(self):
        """Ordens concluídas com peças e ainda sem saída: cria e valida a saída do armazém."""
        tipo = self.env.ref('drivenow_oficina.tipo_consumo', raise_if_not_found=False)
        if not tipo:
            return
        for s in self.filtered(lambda r: r.state == 'done' and r.peca_ids and not r.picking_id):
            origem = tipo.default_location_src_id
            destino = tipo.default_location_dest_id

            # 1. Há peças suficientes na oficina?
            pedidas = defaultdict(float)
            for linha in s.peca_ids:
                pedidas[linha.product_id] += linha.quantity
            faltam = []
            for peca, quantidade in pedidas.items():
                ha = peca.sudo().with_context(location=origem.id).qty_available
                if float_compare(ha, quantidade, precision_rounding=peca.uom_id.rounding) < 0:
                    faltam.append(f'- {peca.display_name}: precisa de {quantidade:g}, há {ha:g}')
            if faltam:
                raise UserError(
                    'Não há peças suficientes no armazém da oficina para concluir esta ordem:\n'
                    + '\n'.join(faltam)
                    + '\n\nCompre as peças em Frota -> Oficina -> Compras de peças e conclua a ordem quando chegarem.')

            # 2. Saída do armazém (OFI/CON/...), com a matrícula no documento de origem
            saida = self.env['stock.picking'].sudo().create({
                'picking_type_id': tipo.id,
                'location_id': origem.id,
                'location_dest_id': destino.id,
                'origin': s._drivenow_origem(),
                'move_ids': [(0, 0, {
                    'product_id': peca.id,
                    'product_uom_qty': quantidade,
                    'location_id': origem.id,
                    'location_dest_id': destino.id,
                }) for peca, quantidade in pedidas.items()],
            })
            saida.action_confirm()
            saida.action_assign()
            for movimento in saida.move_ids:
                movimento.quantity = movimento.product_uom_qty
                movimento.picked = True
            saida.with_context(skip_backorder=True).button_validate()
            if saida.state != 'done':
                raise UserError(f'Não foi possível validar a saída de peças {saida.name}. Veja-a em Frota -> Oficina -> Saídas de peças.')

            valores = {'picking_id': saida.id}
            if not s.amount:
                # O custo da ordem passa a ser o das peças: entra nos relatórios de custos da Frota.
                valores['amount'] = s.custo_pecas
            s.sudo().write(valores)
            linhas = Markup('').join(Markup('<li>%s x %s</li>') % (f'{q:g}', p.display_name) for p, q in pedidas.items())
            s.message_post(body=Markup('<p>Saída de peças <b>%s</b> do armazém da oficina:</p><ul>%s</ul>') % (saida.name, linhas))

    def action_ver_saida_pecas(self):
        self.ensure_one()
        return {
            'type': 'ir.actions.act_window',
            'name': 'Saída de peças',
            'res_model': 'stock.picking',
            'res_id': self.picking_id.id,
            'view_mode': 'form',
        }


class FleetVehicle(models.Model):
    _inherit = 'fleet.vehicle'

    custo_pecas_total = fields.Monetary('Custo em peças', compute='_compute_custo_pecas_total',
                                        currency_field='currency_id',
                                        help='Soma das peças gastas nas revisões e reparações concluídas deste carro.')

    def _compute_custo_pecas_total(self):
        dados = self.env['fleet.vehicle.log.services'].search([
            ('vehicle_id', 'in', self.ids), ('state', '=', 'done'), ('picking_id', '!=', False)])
        por_carro = defaultdict(float)
        for s in dados:
            por_carro[s.vehicle_id.id] += s.custo_pecas
        for v in self:
            v.custo_pecas_total = por_carro.get(v.id, 0.0)
