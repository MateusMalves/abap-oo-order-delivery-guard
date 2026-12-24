*&---------------------------------------------------------------------*
*& Classe ZCL_SD_POLICY_BASE (abstrata)
*&---------------------------------------------------------------------*
*& Base comum das policies: montar veredito aprovado/sinalizado
*& sem repetir a estrutura em cada classe filha.
*&
*& A base NÃO implementa a interface de propósito: quem assina o
*& contrato ZIF_SD_DELIVERY_POLICY é cada policy concreta. A base
*& só compartilha comportamento (helpers protegidos) e força cada
*& filha a dizer o próprio nome (método abstrato policy_name).
*&
*& Equivalente em Python: uma ABC com métodos utilitários e um
*& @abstractmethod que a subclasse é obrigada a implementar.
*&---------------------------------------------------------------------*
CLASS zcl_sd_policy_base DEFINITION
  PUBLIC
  ABSTRACT
  CREATE PUBLIC.

  PUBLIC SECTION.
    " Cada policy concreta diz quem é; o nome vai no veredito e é
    " o que aparece no relatório quando ela bloqueia.
    METHODS policy_name ABSTRACT
      RETURNING
        VALUE(rv_name) TYPE string.

  PROTECTED SECTION.
    METHODS approved
      RETURNING
        VALUE(rs_result) TYPE zif_sd_delivery_policy=>ty_result.

    METHODS flagged
      IMPORTING
        iv_severity      TYPE i
        iv_reason_code   TYPE string
        iv_message       TYPE string
      RETURNING
        VALUE(rs_result) TYPE zif_sd_delivery_policy=>ty_result.

ENDCLASS.


CLASS zcl_sd_policy_base IMPLEMENTATION.

  METHOD approved.
    rs_result = VALUE #(
      policy      = policy_name( )
      severity    = zif_sd_delivery_policy=>c_ok
      blocked     = abap_false
      reason_code = 'OK'
      message     = 'Sem bloqueio nesta policy' ).
  ENDMETHOD.

  METHOD flagged.
    rs_result = VALUE #(
      policy      = policy_name( )
      severity    = iv_severity
      blocked     = xsdbool( iv_severity = zif_sd_delivery_policy=>c_block )
      reason_code = iv_reason_code
      message     = iv_message ).
  ENDMETHOD.

ENDCLASS.
