*&---------------------------------------------------------------------*
*& Classe ZCL_SD_COMPLETENESS_POLICY
*&---------------------------------------------------------------------*
*& Policy de completude do pedido:
*&
*& - Pedido sem item: bloqueio (não há o que entregar).
*& - Todos os itens rejeitados (VBAP-ABGRU preenchido em todos):
*&   bloqueio — entregar pedido 100% rejeitado é erro de processo.
*& - Valor líquido zero com itens válidos: alerta. Pode ser
*&   bonificação/amostra legítima, então não bloqueia; mas merece
*&   olho humano antes da entrega.
*&
*& Contagens chegam prontas no contexto (quem lê VBAP é o
*& relatório, com SELECT agregado). A policy só decide.
*&---------------------------------------------------------------------*
CLASS zcl_sd_completeness_policy DEFINITION
  PUBLIC
  INHERITING FROM zcl_sd_policy_base
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_sd_delivery_policy.

    METHODS policy_name REDEFINITION.

ENDCLASS.


CLASS zcl_sd_completeness_policy IMPLEMENTATION.

  METHOD policy_name.
    rv_name = 'COMPLETENESS'.
  ENDMETHOD.

  METHOD zif_sd_delivery_policy~evaluate.
    IF is_context-item_count = 0.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'NO_ITEMS'
        iv_message     = 'Pedido sem itens (VBAP vazio para este VBELN)' ).
      RETURN.
    ENDIF.

    IF is_context-rejected_count >= is_context-item_count.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'ALL_ITEMS_REJECTED'
        iv_message     = |Todos os { is_context-item_count } itens estão rejeitados (VBAP-ABGRU)| ).
      RETURN.
    ENDIF.

    IF is_context-netwr = 0.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_warning
        iv_reason_code = 'ZERO_VALUE'
        iv_message     = 'Pedido com itens válidos e valor líquido zero' ).
      RETURN.
    ENDIF.

    rs_result = approved( ).
  ENDMETHOD.

ENDCLASS.
