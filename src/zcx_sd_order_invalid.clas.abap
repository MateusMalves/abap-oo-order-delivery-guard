*&---------------------------------------------------------------------*
*& Classe ZCX_SD_ORDER_INVALID
*&---------------------------------------------------------------------*
*& Exceção própria do domínio: o contexto entregue ao guard é
*& inválido (sem pedido, sem cliente, valor negativo...). Isso é
*& erro de quem chamou, não "pedido bloqueado" — por isso exceção,
*& e não um veredito de bloqueio. Bloqueio é regra de negócio e
*& volta como dado (ty_result); entrada impossível é defeito e
*& sobe como CX_.
*&
*& Herda de CX_STATIC_CHECK: quem chama é obrigado pelo compilador
*& a tratar ou declarar RAISING. Equivalente em Python: uma
*& exceção customizada que o type checker cobrasse tratar.
*&---------------------------------------------------------------------*
CLASS zcx_sd_order_invalid DEFINITION
  PUBLIC
  INHERITING FROM cx_static_check
  CREATE PUBLIC.

  PUBLIC SECTION.
    " Detalhe legível do que estava inválido (ex.: 'VBELN vazio').
    DATA mv_detail TYPE string READ-ONLY.

    METHODS constructor
      IMPORTING
        iv_detail TYPE string OPTIONAL
        previous  TYPE REF TO cx_root OPTIONAL.

ENDCLASS.


CLASS zcx_sd_order_invalid IMPLEMENTATION.

  METHOD constructor.
    super->constructor( previous = previous ).
    mv_detail = iv_detail.
  ENDMETHOD.

ENDCLASS.
