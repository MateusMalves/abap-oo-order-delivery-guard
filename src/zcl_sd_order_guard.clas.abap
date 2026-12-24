*&---------------------------------------------------------------------*
*& Classe ZCL_SD_ORDER_GUARD
*&---------------------------------------------------------------------*
*& Serviço que compõe as policies e fecha a decisão do pedido.
*&
*& - Recebe a lista de policies pelo construtor (injeção de
*&   dependência): sem lista, monta o conjunto default. Em
*&   Python: OrderGuard(policies=[...]) com default interno.
*& - Roda TODAS as policies, mesmo depois de um bloqueio: o
*&   relatório mostra todos os motivos de uma vez, em vez de
*&   obrigar o usuário a corrigir um, rodar de novo, descobrir
*&   o próximo. (Fail-fast é para validação de entrada; aqui o
*&   valor está no diagnóstico completo.)
*& - Decisão final = pior severidade entre os vereditos.
*& - Contexto inválido (sem VBELN/KUNNR/moeda, valor ou contagem
*&   negativa) sobe ZCX_SD_ORDER_INVALID: é defeito de quem
*&   chamou, não regra de negócio.
*&
*& O guard não conhece tabela standard nenhuma. Quem lê VBAK/
*& VBAP/KNA1/KNVV/KNKK é o relatório fino; quem decide é aqui.
*& Essa fronteira é o que o degrau de ABAP Unit vai testar.
*&---------------------------------------------------------------------*
CLASS zcl_sd_order_guard DEFINITION
  PUBLIC
  CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES ty_policies
      TYPE STANDARD TABLE OF REF TO zif_sd_delivery_policy WITH EMPTY KEY.

    TYPES: BEGIN OF ty_decision,
             vbeln    TYPE vbak-vbeln,
             kunnr    TYPE vbak-kunnr,
             severity TYPE i,
             blocked  TYPE abap_bool,
             reasons  TYPE string,
             results  TYPE zif_sd_delivery_policy=>ty_results,
           END OF ty_decision.

    METHODS constructor
      IMPORTING
        it_policies TYPE ty_policies OPTIONAL.

    " Fábrica do conjunto padrão, para o relatório não precisar
    " conhecer as classes concretas uma a uma.
    CLASS-METHODS create_default
      RETURNING
        VALUE(ro_guard) TYPE REF TO zcl_sd_order_guard.

    METHODS evaluate
      IMPORTING
        is_context       TYPE zif_sd_delivery_policy=>ty_context
      RETURNING
        VALUE(rs_decision) TYPE ty_decision
      RAISING
        zcx_sd_order_invalid.

  PRIVATE SECTION.
    DATA mt_policies TYPE ty_policies.

    METHODS validate_context
      IMPORTING
        is_context TYPE zif_sd_delivery_policy=>ty_context
      RAISING
        zcx_sd_order_invalid.

ENDCLASS.


CLASS zcl_sd_order_guard IMPLEMENTATION.

  METHOD constructor.
    IF it_policies IS SUPPLIED AND it_policies IS NOT INITIAL.
      mt_policies = it_policies.
    ELSE.
      mt_policies = VALUE #(
        ( NEW zcl_sd_credit_policy( ) )
        ( NEW zcl_sd_master_data_policy( ) )
        ( NEW zcl_sd_completeness_policy( ) ) ).
    ENDIF.
  ENDMETHOD.

  METHOD create_default.
    ro_guard = NEW #( ).
  ENDMETHOD.

  METHOD evaluate.
    validate_context( is_context ).

    rs_decision-vbeln = is_context-vbeln.
    rs_decision-kunnr = is_context-kunnr.
    rs_decision-severity = zif_sd_delivery_policy=>c_ok.

    LOOP AT mt_policies INTO DATA(lo_policy).
      DATA(ls_result) = lo_policy->evaluate( is_context ).
      APPEND ls_result TO rs_decision-results.

      IF ls_result-severity > rs_decision-severity.
        rs_decision-severity = ls_result-severity.
      ENDIF.

      " Só motivo sinalizado entra no resumo; 'OK' de cada policy
      " poluiria a coluna que o usuário lê primeiro.
      IF ls_result-severity > zif_sd_delivery_policy=>c_ok.
        rs_decision-reasons = COND #(
          WHEN rs_decision-reasons IS INITIAL
            THEN |{ ls_result-policy }: { ls_result-message }|
          ELSE |{ rs_decision-reasons }; { ls_result-policy }: { ls_result-message }| ).
      ENDIF.
    ENDLOOP.

    rs_decision-blocked =
      xsdbool( rs_decision-severity = zif_sd_delivery_policy=>c_block ).

    IF rs_decision-reasons IS INITIAL.
      rs_decision-reasons = 'Liberado: nenhuma policy sinalizou'.
    ENDIF.
  ENDMETHOD.

  METHOD validate_context.
    IF is_context-vbeln IS INITIAL.
      RAISE EXCEPTION NEW zcx_sd_order_invalid( iv_detail = 'VBELN vazio' ).
    ENDIF.
    IF is_context-kunnr IS INITIAL.
      RAISE EXCEPTION NEW zcx_sd_order_invalid( iv_detail = 'KUNNR vazio' ).
    ENDIF.
    IF is_context-waerk IS INITIAL.
      RAISE EXCEPTION NEW zcx_sd_order_invalid( iv_detail = 'WAERK (moeda) vazia' ).
    ENDIF.
    IF is_context-netwr < 0.
      RAISE EXCEPTION NEW zcx_sd_order_invalid( iv_detail = 'NETWR negativo' ).
    ENDIF.
    IF is_context-item_count < 0 OR is_context-rejected_count < 0.
      RAISE EXCEPTION NEW zcx_sd_order_invalid( iv_detail = 'Contagem de itens negativa' ).
    ENDIF.
    IF is_context-rejected_count > is_context-item_count.
      RAISE EXCEPTION NEW zcx_sd_order_invalid(
        iv_detail = 'Itens rejeitados maior que total de itens' ).
    ENDIF.
  ENDMETHOD.

ENDCLASS.
