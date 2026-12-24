*&---------------------------------------------------------------------*
*& Interface ZIF_SD_DELIVERY_POLICY
*&---------------------------------------------------------------------*
*& Contrato de uma policy de bloqueio de entrega (SD).
*&
*& Quem implementa esta interface promete uma coisa só: recebe o
*& contexto já montado de um pedido de venda e devolve um veredito
*& (ok / alerta / bloqueio) com código e mensagem. A policy NÃO lê
*& tabela standard, NÃO grava nada e NÃO decide o resultado final:
*& quem agrega os vereditos é o ZCL_SD_ORDER_GUARD.
*&
*& Equivalente em Python: um typing.Protocol com um método
*& evaluate(context) -> Result. O guard depende do contrato, não
*& das classes concretas — é isso que permite trocar/adicionar
*& policy sem tocar no relatório (e testar cada uma isolada).
*&---------------------------------------------------------------------*
INTERFACE zif_sd_delivery_policy PUBLIC.

  " Severidades. Constante nomeada em vez de número mágico espalhado:
  " o guard compara severidade para ficar com a pior, então a ordem
  " numérica importa (bloqueio > alerta > ok).
  CONSTANTS c_ok      TYPE i VALUE 0.
  CONSTANTS c_warning TYPE i VALUE 1.
  CONSTANTS c_block   TYPE i VALUE 2.

  " Contexto de entrada: tudo que uma policy pode olhar, já lido do
  " banco por quem chamou. Campo que a policy não usa, ela ignora.
  " Separar "ler do SAP" de "decidir" é o que torna a regra
  " testável sem sistema (degrau seguinte: ABAP Unit).
  TYPES: BEGIN OF ty_context,
           vbeln            TYPE vbak-vbeln,  " pedido de venda
           kunnr            TYPE vbak-kunnr,  " cliente
           vkorg            TYPE vbak-vkorg,  " organização de vendas
           netwr            TYPE vbak-netwr,  " valor líquido do pedido
           waerk            TYPE vbak-waerk,  " moeda do documento
           lifsk            TYPE vbak-lifsk,  " bloqueio de entrega já gravado
           item_count       TYPE i,           " itens do pedido (VBAP)
           rejected_count   TYPE i,           " itens com motivo de rejeição
           customer_deleted TYPE abap_bool,   " KNA1-LOEVM
           sales_area_block TYPE knvv-lifsd,  " bloqueio de entrega (área de vendas)
           order_block      TYPE knvv-aufsd,  " bloqueio de pedido (área de vendas)
           credit_limit     TYPE knkk-klimk,  " limite de crédito (KNKK)
           credit_exposure  TYPE knkk-skfor,  " recebíveis em aberto (KNKK)
         END OF ty_context.

  " Veredito de UMA policy. reason_code é estável e pesquisável
  " (vai pra log/relatório); message é o texto pra humano.
  TYPES: BEGIN OF ty_result,
           policy      TYPE string,
           severity    TYPE i,
           blocked     TYPE abap_bool,
           reason_code TYPE string,
           message     TYPE string,
         END OF ty_result.

  TYPES ty_results TYPE STANDARD TABLE OF ty_result WITH EMPTY KEY.

  METHODS evaluate
    IMPORTING
      is_context       TYPE ty_context
    RETURNING
      VALUE(rs_result) TYPE ty_result.

ENDINTERFACE.
