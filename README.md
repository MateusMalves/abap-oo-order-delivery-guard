# ABAP OO — Order Delivery Guard (SD)

Relatório clássico em ABAP que responde, para cada pedido de venda de uma organização de vendas: **a entrega está liberada, em alerta ou bloqueada — e por quais motivos, todos de uma vez?**

Projeto da trilha SAP ABAP — degrau **OO ABAP**: classe global `ZCL_*`, interface, herança com classe abstrata, exceção própria `CX_` e separação entre relatório fino (lê o standard) e classe de regra testável (decide). Júnior em SAP, não júnior em engenharia: o desenho é o de um serviço com policies que qualquer backend Python reconhece, aplicado ao vocabulário ABAP.

## Desenho

```
ZSD_ORDER_GUARD_REPORT        relatório fino: SELECTs + contexto + ALV
        │  ty_context
        ▼
ZCL_SD_ORDER_GUARD            serviço: compõe policies, pior severidade vence
        │  evaluate(context) → ty_result
        ├── ZCL_SD_CREDIT_POLICY        KNKK: exposição + pedido × limite
        ├── ZCL_SD_MASTER_DATA_POLICY   KNA1-LOEVM, KNVV-LIFSD/AUFSD, VBAK-LIFSK
        └── ZCL_SD_COMPLETENESS_POLICY  sem itens / tudo rejeitado / valor zero
              ▲ herdam helpers de
        ZCL_SD_POLICY_BASE (abstrata)   approved()/flagged(), policy_name abstrato
              ▲ assinam o contrato
        ZIF_SD_DELIVERY_POLICY          interface: ty_context, ty_result, severidades
ZCX_SD_ORDER_INVALID          exceção própria (CX_STATIC_CHECK) p/ contexto inválido
```

Decisões que o código defende:

- **Policy não lê tabela standard.** Ela recebe `ty_context` pronto e devolve veredito. Quem lê `VBAK/VBAP/KNA1/KNVV/KNKK` é o relatório. É essa fronteira que torna a regra testável sem sistema SAP — o degrau seguinte (ABAP Unit) testa exatamente estas classes com contexto montado à mão.
- **Bloqueio é dado, entrada inválida é exceção.** Pedido bloqueado volta como `ty_result` com código estável (`CREDIT_EXCEEDED`, `ALL_ITEMS_REJECTED`...). Contexto impossível (sem `VBELN`, valor negativo, rejeitados > total) sobe `ZCX_SD_ORDER_INVALID`, herdando de `CX_STATIC_CHECK` para o compilador cobrar tratamento de quem chama.
- **Todas as policies rodam, mesmo após bloqueio.** O relatório mostra todos os motivos de uma vez em vez de obrigar corrigir-um-rodar-de-novo. Fail-fast é para validação de entrada; diagnóstico completo é o valor aqui.
- **Ausência de dado não vira bloqueio inventado.** Cliente sem limite em `KNKK` gera alerta `NO_CREDIT_LIMIT`, não bloqueio. Valor zero com itens válidos gera alerta (pode ser bonificação), não bloqueio.
- **Injeção pelo construtor.** O guard recebe a lista de policies (default: as três acima) e a policy de crédito recebe o limiar de alerta (default 90% do limite). Nada de número mágico enterrado em `IF`, e trocar/adicionar policy não toca no relatório.
- **Leitura sem `SELECT` dentro de `LOOP`:** um `JOIN` (`VBAK`+`KNA1`+`LEFT JOIN KNVV/KNKK`) e contagens de `VBAP` agregadas com `GROUP BY`, casadas em memória por `HASHED TABLE`. Teto de 500 pedidos conferido com aviso, sem truncamento silencioso.

## Conceitos demonstrados

- Classe global `ZCL_*` × classe local: objetos reutilizáveis e testáveis moram em classe global; o relatório é só borda (tela → contexto → ALV)
- Interface `ZIF_*` como contrato (`ty_context`/`ty_result` públicos, severidades como constantes nomeadas) — o `Protocol` do Python
- Herança simples com classe abstrata: helpers protegidos compartilhados + método abstrato `policy_name` que cada filha é obrigada a implementar — a `ABC` do Python
- Polimorfismo de verdade: o guard itera `REF TO zif_sd_delivery_policy` sem conhecer as classes concretas (strategy pattern)
- Exceção própria `ZCX_*` herdando de `CX_STATIC_CHECK`, com `mv_detail` legível e `previous` encadeável
- `TRY/CATCH` por linha no relatório: contexto inválido vira alerta naquela linha, não derruba o relatório inteiro
- Construtores modernos: `VALUE`, `COND`, `SWITCH`, `xsdbool`, string templates
- `sy-subrc` tratado com significado: pedido sem item não aparece no `GROUP BY`, e `item_count = 0` é justamente o caso que a policy bloqueia — ausência esperada não é erro de leitura

## Limitações conhecidas (documentadas no código)

- **Não executado em sistema SAP produtivo nem de prática** — não há sistema SAP disponível neste ambiente. Tabelas/campos (`VBAK`, `VBAP`, `KNA1`, `KNVV`, `KNKK`) são os standard do SD; a validação é lint estático + revisão.
- A área de controle de crédito (`KNKK-KKBER`) é parâmetro de tela porque o mapeamento organização de vendas → área de crédito depende da configuração de cada cliente. Vazia, a policy de crédito responde alerta `NO_CREDIT_LIMIT`.
- Os limiares (90% para alerta de crédito) e o conjunto de policies são ilustrativos de estudo, não regra de nenhum cliente real. Em projeto real, bloqueio de entrega/crédito tem processo próprio (ex.: liberação em `VKM1`/`VKM3`, verificações do standard) — este guard **enxerga e reporta**, não grava bloqueio nem libera nada. Nenhum `UPDATE`/`BAPI` aqui, de propósito.
- `NETWR` é somado à exposição sem conversão de moeda: se a moeda do documento divergir da moeda do limite em `KNKK`, a comparação de crédito fica aproximada. Documentado, não escondido.
- Testes ABAP Unit são o próximo degrau da trilha e vão cobrir estas classes; neste degrau a prova é o desenho testável (regra sem leitura de tabela).

## Estrutura

```
src/
  zif_sd_delivery_policy.intf.abap     " interface/contrato das policies
  zcl_sd_policy_base.clas.abap         " base abstrata (helpers + policy_name)
  zcl_sd_credit_policy.clas.abap       " policy de crédito (KNKK)
  zcl_sd_master_data_policy.clas.abap  " policy de cadastro/bloqueios gravados
  zcl_sd_completeness_policy.clas.abap " policy de completude do pedido
  zcl_sd_order_guard.clas.abap         " serviço que compõe e decide
  zcx_sd_order_invalid.clas.abap       " exceção própria
  zsd_order_guard_report.prog.abap     " relatório fino (SELECTs + ALV)
EXPLICACAO.md                          " explicação conceito a conceito, ancorada em SQL/Python
abaplint.json                          " configuração do lint estático
.github/workflows/abaplint.yml         " CI: abaplint a cada push/PR
```

Nomes de arquivo no padrão abapGit (`<objeto>.<tipo>.abap`), prontos para importar num sistema de prática quando houver um.

## Validação

- Lint estático com [abaplint](https://abaplint.org): **0 issues** (local e na CI).
- Código em sintaxe ABAP 7.54, revisado estaticamente.

> Honestidade de escopo: projeto de estudo da trilha SAP ABAP. Não foi executado em sistema SAP produtivo nem em sistema de prática ligado.

## Como executar (com um sistema SAP de prática)

1. Importe via abapGit (ou crie manualmente na `SE24`/`SE38`): interface `ZIF_SD_DELIVERY_POLICY`, classes `ZCL_SD_*`/`ZCX_SD_ORDER_INVALID` e programa `ZSD_ORDER_GUARD_REPORT`, colando o conteúdo de cada arquivo de `src/`.
2. Crie o elemento de texto `001` ("Filtros") no programa.
3. Execute com `F8` numa organização de vendas com pedidos; confira um pedido bloqueado manualmente na `VA03` (bloqueios no cabeçalho) e o limite do cliente na `FD33`/`UKM_BP` conforme a versão.

## Trilha

Degraus anteriores: ALV + Open SQL (`abap-stock-report-alv`), seleção com validação (`abap-po-selection-validation`), tabelas internas (`abap-internal-tables-stock-recon`). Próximos, nesta ordem: ABAP Unit (testes destas classes), CDS views, upload — base clássica antes de RAP.
