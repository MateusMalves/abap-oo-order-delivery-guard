*&---------------------------------------------------------------------*
*& Classe ZCL_SD_MASTER_DATA_POLICY
*&---------------------------------------------------------------------*
*& Policy de cadastro/bloqueios já gravados no standard:
*&
*& - Cliente marcado para eliminação (KNA1-LOEVM): bloqueio.
*& - Bloqueio de entrega/pedido na área de vendas
*&   (KNVV-LIFSD / KNVV-AUFSD): bloqueio, com o código gravado
*&   na mensagem — quem lê o relatório precisa saber QUAL
*&   bloqueio é, não só que existe um.
*& - Bloqueio de entrega já gravado no próprio pedido
*&   (VBAK-LIFSK): bloqueio pelo mesmo motivo. O guard não
*&   "libera" nada; ele só enxerga e reporta.
*&
*& Ordem importa: cadastro eliminado é o fato mais grave e é
*& checado primeiro; o primeiro bloqueio encontrado é o veredito
*& desta policy (as outras policies continuam rodando no guard).
*&---------------------------------------------------------------------*
CLASS zcl_sd_master_data_policy DEFINITION
  PUBLIC
  INHERITING FROM zcl_sd_policy_base
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_sd_delivery_policy.

    METHODS policy_name REDEFINITION.

ENDCLASS.


CLASS zcl_sd_master_data_policy IMPLEMENTATION.

  METHOD policy_name.
    rv_name = 'MASTER_DATA'.
  ENDMETHOD.

  METHOD zif_sd_delivery_policy~evaluate.
    IF is_context-customer_deleted = abap_true.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'CUSTOMER_DELETED'
        iv_message     = 'Cliente marcado para eliminação (KNA1-LOEVM)' ).
      RETURN.
    ENDIF.

    IF is_context-sales_area_block IS NOT INITIAL.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'SALES_AREA_DELIVERY_BLOCK'
        iv_message     = |Bloqueio de entrega na área de vendas (KNVV-LIFSD = { is_context-sales_area_block })| ).
      RETURN.
    ENDIF.

    IF is_context-order_block IS NOT INITIAL.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'SALES_AREA_ORDER_BLOCK'
        iv_message     = |Bloqueio de pedido na área de vendas (KNVV-AUFSD = { is_context-order_block })| ).
      RETURN.
    ENDIF.

    IF is_context-lifsk IS NOT INITIAL.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'EXISTING_DELIVERY_BLOCK'
        iv_message     = |Pedido já tem bloqueio de entrega gravado (VBAK-LIFSK = { is_context-lifsk })| ).
      RETURN.
    ENDIF.

    rs_result = approved( ).
  ENDMETHOD.

ENDCLASS.
