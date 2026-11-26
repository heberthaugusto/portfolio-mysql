-- Relatório: Monitoramento de Pedidos do Site com Suspeita de Fraude
-- Descrição:
--    Identifica pedidos potencialmente fraudulentos monitorando produtos de
--    alto risco e analisando o histórico de compras do cliente, para prevenir chargebacks.
--
-- Contexto: ambiente ERP
-- Banco de dados: MySQL
--
-- Objetivo:
--    Reduzir perdas financeiras identificando pedidos suspeitos que podem ser
--    contestados (chargeback) no futuro. Foca em itens de alto risco e em
--    clientes novos ou com baixa frequência de compra.
--
-- Regras de negócio:
--    - Destaca os "produtos visados" (Prod_Visados), informados em uma lista de códigos
--    - Identifica se o pedido contém só itens de alto risco ou itens mistos
--    - Filtra clientes novos ou de baixa frequência, por um limite de vendas concluídas
--    - Considera só formas de pagamento sujeitas a contestação e filtra por flags do pedido
--    - Simplifica o nome da transportadora para facilitar a conferência logística
--
-- Versão de demonstração:
--    A lista de produtos e o limite de vendas são ilustrativos. Os critérios
--    usados em produção não são publicados.
--
-- Parâmetros:
--    $LJ -> Número da loja
--    $DI -> Data inicial
--    $DF -> Data final
--
-- Saída:
--    Pedido          -> Número interno do pedido
--    Emissao         -> Data de emissão (DD/MM/AA)
--    Cliente         -> Nome do cliente (truncado)
--    Pedido_Site     -> Número do pedido na plataforma de e-commerce
--    Valor_Total     -> Valor total do pedido (itens + extras)
--    Status_Pedido   -> Status atual (Reservado, Vendido, Cancelado)
--    Quant_Vendas_Cl -> Total de vendas concluídas do cliente (ajuda a identificar clientes novos)
--    Prod_Visados    -> Flag (SIM/NAO) se o pedido contém produtos visados
--    Outros_Prod     -> Flag (SIM/NAO) se o pedido contém produtos comuns
--    Transporte      -> Transportadora ou forma de entrega simplificada

%vars
$LJ = {:store:Loja;1;s}
$DI = {:d:Data Inicial}
$DF = {:d:Data    Final}
%
SELECT
  eord.ordno AS Pedido,
  DATE_FORMAT(eord.date,"%d/%m/%y") AS Emissao,
  LEFT(custp.name,20) AS Cliente,
  LPAD(eord.auxLong6,11," ") AS Pedido_Site,
  (eord.amount + eord.other) AS Valor_Total,
  
  CASE eord.status
    WHEN 2 THEN 'Reservado'
    WHEN 3 THEN 'Vendido'
    WHEN 5 THEN 'Cancelado'
    ELSE CONCAT('Status ', eord.status) 
  END AS Status_Pedido,

  (SELECT COUNT(*) 
   FROM sqldados.eord eord_vendas 
   WHERE eord_vendas.custno = eord.custno 
     AND eord_vendas.status = 3
  ) AS Quant_Vendas_Cl,

  IF(EXISTS(
    SELECT 1 
    FROM sqldados.eoprd 
    WHERE eoprd.storeno = eord.storeno 
      AND eoprd.ordno = eord.ordno 
      AND CAST(eoprd.prdno AS UNSIGNED) IN (
        1001, 1002, 1003, 1004, 1005, 1006)
  ), 'SIM', 'NAO') AS Prod_Visados,

  CASE
    WHEN NOT EXISTS (
      SELECT 1
      FROM sqldados.eoprd op_vis
      WHERE op_vis.storeno = eord.storeno
        AND op_vis.ordno   = eord.ordno
        AND CAST(op_vis.prdno AS UNSIGNED) IN (
        1001, 1002, 1003, 1004, 1005, 1006)
    ) THEN NULL

    WHEN EXISTS (
      SELECT 1
      FROM sqldados.eoprd op_out
      WHERE op_out.storeno = eord.storeno
        AND op_out.ordno   = eord.ordno
        AND CAST(op_out.prdno AS UNSIGNED) NOT IN (
        1001, 1002, 1003, 1004, 1005, 1006)
    ) THEN 'SIM'

    ELSE 'NAO'
  END AS Outros_Prod,

  CASE 
    WHEN carr.name = 'COOP. MOTOCICLISTAS DE BH E RM LTDA' THEN 'Coopermoto'
    WHEN carr.name = 'MANDAE SERVICOS DE CONSULTORIA' THEN 'Mandae'
    WHEN carr.name = 'EMPRESA BRAS CORREIOS E TELEGRAFOS' THEN 'Correios'
    WHEN carr.name = 'NOME DA LOJA LTDA' THEN 'Entrega própria'
    WHEN carr.name IS NULL OR TRIM(carr.name) = '' THEN 'Retirada ou Curso'
    ELSE carr.name 
  END AS Transporte

FROM
  sqldados.eord
LEFT JOIN
  sqldados.custp ON (eord.custno = custp.no)
LEFT JOIN
  sqldados.carr ON (carr.no = eord.padbyte)
LEFT JOIN
  sqldados.paym ON (paym.no = eord.paymno)

WHERE
  eord.storeno = [$LJ] AND
  (eord.date BETWEEN [$DI] AND [$DF]) AND
  eord.bits2&4096 = 4096 AND
  eord.auxLong6 > 0 AND
  paym.name <> 'PIX'

HAVING Quant_Vendas_Cl <= 3

ORDER BY
  Quant_Vendas_Cl ASC,
  Pedido_Site DESC
