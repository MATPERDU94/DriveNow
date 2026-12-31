{
    'name': 'DriveNow - Oficina e peças',
    'version': '19.0.1.1.0',
    'summary': 'DriveNow: armazém da oficina, peças usadas nas revisões e reparações, compras automáticas (diagrama 7)',
    'description': """
Armazém "Oficina DriveNow" com as peças das revisões e das reparações simples.

- 11 peças com stock, preço de compra, IVA de 23 % e fornecedor (documento "Oficina, revisões e peças").
- Regras de mínimo e máximo: quando uma peça desce abaixo do mínimo, o Odoo cria sozinho
  um pedido de cotação ao fornecedor, com a quantidade que falta para chegar ao máximo.
- Separador "Peças usadas" nas ordens de revisão e nas reparações de danos: ao concluir a ordem,
  a saída do armazém (Consumo na oficina) é criada e validada sozinha, com a matrícula do carro.
- Custo em peças de cada ordem e de cada carro.
- Botão "Criar fatura" no pedido de compra.
- Menu Frota -> Oficina.
""",
    'category': 'Human Resources/Fleet',
    'depends': ['drivenow_danos', 'stock', 'purchase_stock'],
    'data': [
        'security/ir.model.access.csv',
        'data/oficina_data.xml',
        'data/pecas_data.xml',
        'data/iva_pecas.xml',
        'views/oficina_views.xml',
        'views/pecas_usadas_views.xml',
        'views/compras_views.xml',
    ],
    'post_init_hook': 'post_init_hook',
    'installable': True,
    'license': 'LGPL-3',
}
