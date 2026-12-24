*&---------------------------------------------------------------------*
*& Classe ZCL_SD_CREDIT_POLICY
*&---------------------------------------------------------------------*
*& Policy de crédito: exposição atual (KNKK-SKFOR, recebíveis em
*& aberto) + valor deste pedido (VBAK-NETWR) contra o limite
*& (KNKK-KLIMK).
*&
*& - Acima do limite: bloqueio.
*& - Acima do limiar de alerta (default 90% do limite): alerta,
*&   não bloqueio — quem decide liberar é o processo de crédito,
*&   não este relatório.
*& - Sem limite cadastrado (KLIMK = 0): alerta, nunca bloqueio
*&   inventado. Ausência de dado não é prova de inadimplência;
*&   bloquear por falta de cadastro travaria cliente novo à toa.
*&
*& O limiar entra pelo construtor (injeção de configuração): em
*& Python seria CreditPolicy(warning_ratio=0.90). Nada de número
*& mágico enterrado no meio do IF.
*&---------------------------------------------------------------------*
CLASS zcl_sd_credit_policy DEFINITION
  PUBLIC
  INHERITING FROM zcl_sd_policy_base
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_sd_delivery_policy.

    METHODS constructor
      IMPORTING
        iv_warning_ratio TYPE decfloat34 DEFAULT '0.90'.

    METHODS policy_name REDEFINITION.

  PRIVATE SECTION.
    DATA mv_warning_ratio TYPE decfloat34.

ENDCLASS.


CLASS zcl_sd_credit_policy IMPLEMENTATION.

  METHOD constructor.
    super->constructor( ).
    mv_warning_ratio = iv_warning_ratio.
  ENDMETHOD.

  METHOD policy_name.
    rv_name = 'CREDIT'.
  ENDMETHOD.

  METHOD zif_sd_delivery_policy~evaluate.
    DATA(lv_total) = is_context-credit_exposure + is_context-netwr.

    IF is_context-credit_limit <= 0.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_warning
        iv_reason_code = 'NO_CREDIT_LIMIT'
        iv_message     = 'Cliente sem limite de crédito cadastrado (KNKK)' ).
      RETURN.
    ENDIF.

    IF lv_total > is_context-credit_limit.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_block
        iv_reason_code = 'CREDIT_EXCEEDED'
        iv_message     = |Exposição + pedido ({ lv_total }) acima do limite ({ is_context-credit_limit })| ).
      RETURN.
    ENDIF.

    IF lv_total >= is_context-credit_limit * mv_warning_ratio.
      rs_result = flagged(
        iv_severity    = zif_sd_delivery_policy=>c_warning
        iv_reason_code = 'CREDIT_NEAR_LIMIT'
        iv_message     = |Exposição + pedido ({ lv_total }) perto do limite ({ is_context-credit_limit })| ).
      RETURN.
    ENDIF.

    rs_result = approved( ).
  ENDMETHOD.

ENDCLASS.
