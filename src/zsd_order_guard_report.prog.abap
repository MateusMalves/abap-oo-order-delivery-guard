*&---------------------------------------------------------------------*
*& Report ZSD_ORDER_GUARD_REPORT
*&---------------------------------------------------------------------*
*& Relatório FINO de propósito: lê o standard, monta o contexto,
*& chama o ZCL_SD_ORDER_GUARD e mostra a decisão em ALV. Nenhuma
*& regra de bloqueio mora aqui — regra mora nas policies
*& (ZCL_SD_*_POLICY), atrás da interface ZIF_SD_DELIVERY_POLICY.
*&
*& Pergunta que ele responde: para cada pedido da organização de
*& vendas, a entrega está liberada, em alerta ou bloqueada — e
*& por quais motivos (todos de uma vez)?
*&
*& Leitura (sem SELECT dentro de LOOP):
*&   1. VBAK + KNA1 + KNVV + KNKK num JOIN só (LEFT JOIN onde o
*&      cadastro pode não existir: área de vendas e crédito).
*&   2. Contagem de itens/rejeitados de VBAP com SELECT agregado
*&      GROUP BY, casada em memória por HASHED TABLE.
*&---------------------------------------------------------------------*
REPORT zsd_order_guard_report.

DATA gv_vbeln TYPE vbak-vbeln.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-001.
  PARAMETERS p_vkorg TYPE vbak-vkorg OBLIGATORY.
  " Área de controle de crédito: depende da configuração do
  " cliente (KNKK-KKBER). Vazia = sem linha de crédito no JOIN,
  " e a policy de crédito responde NO_CREDIT_LIMIT (alerta).
  PARAMETERS p_kkber TYPE knkk-kkber.
  SELECT-OPTIONS s_vbeln FOR gv_vbeln.
SELECTION-SCREEN END OF BLOCK b1.

TYPES: BEGIN OF ty_order,
         vbeln   TYPE vbak-vbeln,
         kunnr   TYPE vbak-kunnr,
         vkorg   TYPE vbak-vkorg,
         netwr   TYPE vbak-netwr,
         waerk   TYPE vbak-waerk,
         lifsk   TYPE vbak-lifsk,
         name1   TYPE kna1-name1,
         loevm   TYPE kna1-loevm,
         lifsd   TYPE knvv-lifsd,
         aufsd   TYPE knvv-aufsd,
         klimk   TYPE knkk-klimk,
         skfor   TYPE knkk-skfor,
       END OF ty_order.

TYPES: BEGIN OF ty_item_count,
         vbeln          TYPE vbap-vbeln,
         item_count     TYPE i,
         rejected_count TYPE i,
       END OF ty_item_count.

TYPES: BEGIN OF ty_output,
         vbeln    TYPE vbak-vbeln,
         kunnr    TYPE vbak-kunnr,
         name1    TYPE kna1-name1,
         netwr    TYPE vbak-netwr,
         waerk    TYPE vbak-waerk,
         decision TYPE string,
         severity TYPE i,
         reasons  TYPE string,
       END OF ty_output.

START-OF-SELECTION.
  PERFORM run.

*&---------------------------------------------------------------------*
*& Leitura + decisão + ALV. Separado em FORM só para o
*& START-OF-SELECTION ficar legível; a regra continua nas classes.
*&---------------------------------------------------------------------*
FORM run.
  DATA lt_orders TYPE STANDARD TABLE OF ty_order WITH EMPTY KEY.
  DATA lt_output TYPE STANDARD TABLE OF ty_output WITH EMPTY KEY.

  SELECT a~vbeln, a~kunnr, a~vkorg, a~netwr, a~waerk, a~lifsk,
         k~name1, k~loevm, v~lifsd, v~aufsd, c~klimk, c~skfor
    FROM vbak AS a
    INNER JOIN kna1 AS k
      ON k~kunnr = a~kunnr
    LEFT OUTER JOIN knvv AS v
      ON  v~kunnr = a~kunnr
      AND v~vkorg = a~vkorg
      AND v~vtweg = a~vtweg
      AND v~spart = a~spart
    LEFT OUTER JOIN knkk AS c
      ON  c~kunnr = a~kunnr
      AND c~kkber = @p_kkber
    WHERE a~vkorg = @p_vkorg
      AND a~vbeln IN @s_vbeln
    INTO TABLE @lt_orders
    UP TO 500 ROWS.

  IF sy-subrc <> 0 OR lt_orders IS INITIAL.
    MESSAGE 'Nenhum pedido encontrado para os filtros informados' TYPE 'S'.
    RETURN.
  ENDIF.

  " Teto conferido, não truncamento silencioso: se bateu em 500,
  " o usuário precisa estreitar o filtro em vez de confiar numa
  " lista parcial achando que viu tudo.
  IF lines( lt_orders ) >= 500.
    MESSAGE 'Limite de 500 pedidos atingido: estreite os filtros' TYPE 'W'.
  ENDIF.

  " Contagens de VBAP de uma vez, agregadas no banco.
  DATA lt_counts TYPE HASHED TABLE OF ty_item_count
                 WITH UNIQUE KEY vbeln.
  DATA lt_rejected TYPE HASHED TABLE OF ty_item_count
                   WITH UNIQUE KEY vbeln.

  SELECT vbeln, COUNT(*) AS item_count
    FROM vbap
    FOR ALL ENTRIES IN @lt_orders
    WHERE vbeln = @lt_orders-vbeln
    GROUP BY vbeln
    INTO CORRESPONDING FIELDS OF TABLE @lt_counts.

  SELECT vbeln, COUNT(*) AS rejected_count
    FROM vbap
    FOR ALL ENTRIES IN @lt_orders
    WHERE vbeln = @lt_orders-vbeln
      AND abgru <> @space
    GROUP BY vbeln
    INTO CORRESPONDING FIELDS OF TABLE @lt_rejected.

  DATA(lo_guard) = zcl_sd_order_guard=>create_default( ).

  LOOP AT lt_orders INTO DATA(ls_order).
    DATA(ls_count) = VALUE ty_item_count( ).
    READ TABLE lt_counts INTO ls_count
      WITH TABLE KEY vbeln = ls_order-vbeln.
    " sy-subrc <> 0 aqui é legítimo: pedido sem item não aparece
    " no GROUP BY, e item_count = 0 é exatamente o caso que a
    " policy de completude bloqueia. Não é erro de leitura.

    DATA(ls_rejected) = VALUE ty_item_count( ).
    READ TABLE lt_rejected INTO ls_rejected
      WITH TABLE KEY vbeln = ls_order-vbeln.

    DATA(ls_context) = VALUE zif_sd_delivery_policy=>ty_context(
      vbeln            = ls_order-vbeln
      kunnr            = ls_order-kunnr
      vkorg            = ls_order-vkorg
      netwr            = ls_order-netwr
      waerk            = ls_order-waerk
      lifsk            = ls_order-lifsk
      item_count       = ls_count-item_count
      rejected_count   = ls_rejected-rejected_count
      customer_deleted = xsdbool( ls_order-loevm IS NOT INITIAL )
      sales_area_block = ls_order-lifsd
      order_block      = ls_order-aufsd
      credit_limit     = ls_order-klimk
      credit_exposure  = ls_order-skfor ).

    TRY.
        DATA(ls_decision) = lo_guard->evaluate( ls_context ).
      CATCH zcx_sd_order_invalid INTO DATA(lx_invalid).
        " Contexto inválido vindo do standard é defeito de dado,
        " não motivo para derrubar o relatório inteiro: a linha
        " entra como alerta com o detalhe, e o resto continua.
        ls_decision = VALUE #(
          vbeln    = ls_order-vbeln
          kunnr    = ls_order-kunnr
          severity = zif_sd_delivery_policy=>c_warning
          blocked  = abap_false
          reasons  = |Contexto inválido: { lx_invalid->mv_detail }| ).
    ENDTRY.

    APPEND VALUE ty_output(
      vbeln    = ls_order-vbeln
      kunnr    = ls_order-kunnr
      name1    = ls_order-name1
      netwr    = ls_order-netwr
      waerk    = ls_order-waerk
      decision = SWITCH #( ls_decision-severity
                    WHEN zif_sd_delivery_policy=>c_block   THEN 'BLOQUEADO'
                    WHEN zif_sd_delivery_policy=>c_warning THEN 'ALERTA'
                    ELSE 'LIBERADO' )
      severity = ls_decision-severity
      reasons  = ls_decision-reasons ) TO lt_output.
  ENDLOOP.

  " Pior primeiro: quem abre o relatório quer ver bloqueio antes
  " de liberação.
  SORT lt_output BY severity DESCENDING vbeln ASCENDING.

  TRY.
      cl_salv_table=>factory(
        IMPORTING
          r_salv_table = DATA(lo_alv)
        CHANGING
          t_table      = lt_output ).
      lo_alv->get_columns( )->set_optimize( abap_true ).
      lo_alv->display( ).
    CATCH cx_salv_msg INTO DATA(lx_alv).
      MESSAGE lx_alv->get_text( ) TYPE 'E'.
  ENDTRY.
ENDFORM.
