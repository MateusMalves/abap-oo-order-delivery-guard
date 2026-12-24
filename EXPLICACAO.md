# Explicação — OO ABAP ancorado em Python/SQL

Degrau 3 da escada: **OO ABAP** (classe global, interface, herança, exceção `CX_`, relatório fino + classe de regra testável).

Você já sabe OO. Este arquivo não ensina OO — traduz o que você faz em Python para o vocabulário ABAP, bloco a bloco, para você replicar o projeto sozinho e defender cada escolha em entrevista.

## O mapa Python → ABAP deste projeto

| Python (o que você já faz) | ABAP (este projeto) |
|---|---|
| `typing.Protocol` com `evaluate(ctx) -> Result` | `ZIF_SD_DELIVERY_POLICY` com método `evaluate` |
| `@dataclass` de entrada/saída | `ty_context` / `ty_result` (tipos da interface) |
| `ABC` com helper + `@abstractmethod` | `ZCL_SD_POLICY_BASE` abstrata, `policy_name` abstrato |
| Subclasse que assina o Protocol | `ZCL_SD_*_POLICY` herdando da base + `INTERFACES` |
| Service que recebe `list[Policy]` no construtor | `ZCL_SD_ORDER_GUARD` com `ty_policies` no construtor |
| Exceção customizada | `ZCX_SD_ORDER_INVALID` herdando de `CX_STATIC_CHECK` |
| CLI/controller fino que lê o banco e chama o service | `ZSD_ORDER_GUARD_REPORT` (SELECTs + ALV) |
| Enum de severidade ordenável | Constantes `c_ok/c_warning/c_block` (0/1/2) |
| `raise ValueError("...")` | `RAISE EXCEPTION NEW zcx_sd_order_invalid( ... )` |
| `try/except` por item do lote | `TRY/CATCH` por linha do relatório |

## Por que esta fronteira (a decisão central)

A regra de bloqueio **não lê tabela standard**. O relatório lê `VBAK/VBAP/KNA1/KNVV/KNKK`, monta um `ty_context` e entrega para o guard. As policies só olham o contexto.

Em Python você faz isso quando separa repository de service: o service recebe um objeto pronto e decide; quem fala com o banco é a borda. Aqui é idêntico, e o motivo é o mesmo: **testabilidade**. No próximo degrau (ABAP Unit), o teste monta um `ty_context` à mão — cliente estourado, pedido sem item — e chama `evaluate` sem precisar de pedido de verdade gravado em tabela nenhuma. Se a policy fizesse `SELECT` dentro dela, teste exigiria dado no banco, que é o pesadelo que você já conhece de teste de integração disfarçado de unitário.

Frase de entrevista: *"relatório fino, regra em classe global atrás de interface; a classe não lê tabela, recebe contexto — por isso dá pra testar com ABAP Unit sem depender de dado produtivo."*

## Bloco a bloco

### 1. `ZIF_SD_DELIVERY_POLICY` — o contrato

Três coisas moram na interface, e cada uma tem motivo:

- **Severidades como constantes** (`c_ok=0`, `c_warning=1`, `c_block=2`). O guard fica com a *pior* severidade comparando números, então a ordem numérica é parte do contrato. Número mágico (`severity = 2`) espalhado pelo código quebraria em silêncio se alguém renumerasse.
- **`ty_context`** — tudo que uma policy *pode* olhar. Policy que não usa um campo ignora. É o `dataclass` de entrada: um objeto só, em vez de método com 13 parâmetros (que em ABAP vira pesadelo de assinatura e em Python você também não faria).
- **`ty_result`** — veredito com `reason_code` estável (`CREDIT_EXCEEDED`) separado de `message` para humano. Código estável é o que vai para log, filtro e teste; mensagem pode mudar de texto sem quebrar nada. Igual separar `error_code` de `detail` numa API.

### 2. `ZCL_SD_POLICY_BASE` — herança sem assinar o contrato

A base é `ABSTRACT`, tem helpers protegidos (`approved`, `flagged`) e um método abstrato `policy_name`. Repare: **a base não implementa a interface**. Quem assina `ZIF_SD_DELIVERY_POLICY` é cada policy concreta.

Por quê? Porque a base não sabe avaliar nada — ela só monta veredito. Se ela implementasse a interface, teria que fingir um `evaluate`. Herança aqui é para compartilhar comportamento de montagem; interface é o contrato de avaliação. São dois eixos diferentes, e misturar os dois é o erro clássico de OO que você já viu em Python (classe base que vira Deus).

`flagged` deriva `blocked` da severidade com `xsdbool( ... )` — ninguém preenche `blocked` à mão e corre o risco de `severity = bloqueio` com `blocked = false`. Um fato, um lugar.

### 3. As três policies — uma regra, uma classe

Cada policy é pequena de propósito e segue o mesmo roteiro: checa do mais grave para o menos grave, retorna no primeiro fato que decide, senão `approved( )`.

- **Crédito** (`ZCL_SD_CREDIT_POLICY`): exposição (`KNKK-SKFOR`) + valor do pedido (`VBAK-NETWR`) contra limite (`KNKK-KLIMK`). Dois detalhes para defender:
  - O limiar de alerta (90%) entra pelo **construtor**, não é número enterrado no `IF`. Em Python: `CreditPolicy(warning_ratio=0.90)`. Configuração injetada é testável (teste usa 0.50 e prova o ramo) e ajustável sem editar regra.
  - Sem limite cadastrado (`KLIMK = 0`) → **alerta**, não bloqueio. Ausência de dado não é prova de inadimplência. Bloquear por falta de cadastro travaria todo cliente novo. Essa é a diferença entre regra de negócio e chute.
- **Cadastro** (`ZCL_SD_MASTER_DATA_POLICY`): bloqueios já gravados no standard (`KNA1-LOEVM`, `KNVV-LIFSD/AUFSD`, `VBAK-LIFSK`). A mensagem carrega o **código gravado** (`LIFSD = 01`), porque "existe um bloqueio" não ajuda quem precisa liberar.
- **Completude** (`ZCL_SD_COMPLETENESS_POLICY`): sem itens ou tudo rejeitado (`VBAP-ABGRU`) bloqueia; valor zero com item válido só alerta — bonificação/amostra é processo legítimo.

Repare que nenhuma policy sabe que as outras existem. Adicionar uma quarta (ex.: estoque insuficiente) é criar classe nova e incluí-la na lista do guard — relatório e policies existentes não mudam. Aberto para extensão, fechado para modificação, sem citar SOLID em voz alta na entrevista.

### 4. `ZCL_SD_ORDER_GUARD` — o serviço que compõe

- **Construtor recebe a lista de policies** (injeção de dependência). Sem lista, monta o default. `create_default( )` é a fábrica para o relatório não conhecer classe concreta uma a uma. Em teste, você injeta uma policy falsa e prova o guard isolado — igual mock em Python, mas sem framework: é só outra classe que assina a interface.
- **Roda todas as policies mesmo após bloqueio.** Decisão deliberada: diagnóstico completo > fail-fast. O usuário corrige tudo de uma vez. (Fail-fast continua valendo onde ele pertence: validação de entrada, logo abaixo.)
- **Decisão = pior severidade**, `reasons` só com o que foi sinalizado (o `OK` de cada policy poluiria a coluna principal).
- **`validate_context` sobe exceção**: sem `VBELN`/`KUNNR`/moeda, valor negativo, rejeitados > total. Isso é defeito de quem chamou, não regra de negócio — por isso exceção, e não veredito de bloqueio. Misturar os dois faria "pedido bloqueado" significar também "programador errou", e aí ninguém confia no relatório.

### 5. `ZCX_SD_ORDER_INVALID` — exceção própria

Herda de `CX_STATIC_CHECK`: o compilador obriga quem chama a tratar (`CATCH`) ou declarar `RAISING` na assinatura. É a exceção checked do Java — em Python não existe equivalente forçado, então pensa assim: é o `mypy` cobrando que você não ignore um erro conhecido.

`mv_detail` é `READ-ONLY` para fora: quem captura lê o detalhe, ninguém altera a exceção depois de lançada. `previous` permite encadear causa, igual `raise ... from e`.

Convenção de nome que recrutador SAP lê de olho: `ZCL_` classe, `ZIF_` interface, `ZCX_` exceção, `Z` = namespace do cliente (objeto seu, nunca objeto standard modificado).

### 6. `ZSD_ORDER_GUARD_REPORT` — relatório fino

Só três trabalhos: ler, montar contexto, mostrar.

- **Um JOIN** para cabeçalho/cadastro/crédito. `LEFT OUTER JOIN` em `KNVV` e `KNKK` porque cadastro de área de vendas e limite de crédito **podem não existir** — `INNER JOIN` sumiria com o pedido da lista em silêncio, que é o pior bug de relatório (o pedido problemático é justamente o que some). Em SQL você já sabe: `LEFT JOIN` quando ausência é informação.
- **Contagens de `VBAP` agregadas** com `GROUP BY` + `FOR ALL ENTRIES`, casadas por `HASHED TABLE` (degrau 2 aplicado, não repetido como tema). Sem `SELECT` dentro de `LOOP`.
- **`sy-subrc` com significado**: pedido sem item não aparece no `GROUP BY`; `item_count` fica 0 e a policy de completude bloqueia. Ausência esperada tratada como dado, não como erro.
- **`TRY/CATCH` por linha**: contexto inválido vindo do standard vira alerta naquela linha com o detalhe; o resto do relatório continua. Derrubar 500 linhas por causa de uma é o `except` genérico que você não escreveria em Python.
- **Teto de 500 conferido**: bateu no teto, avisa. `UP TO ROWS` sem aviso é truncamento silencioso.
- ALV ordenado pior-primeiro: quem abre quer ver bloqueio antes de liberação.

## Roteiro de replicação (sozinho, na ordem)

1. Crie a interface `ZIF_SD_DELIVERY_POLICY` (`SE24` → Interface, ou ADT). Constantes, `ty_context`, `ty_result`, método `evaluate`. **Ela vem primeiro** porque todo o resto depende do contrato — igual definir o `Protocol` antes das implementações.
2. Crie `ZCX_SD_ORDER_INVALID` herdando de `CX_STATIC_CHECK`, com `mv_detail READ-ONLY` e construtor chamando `super->constructor( previous = previous )`.
3. Crie a base abstrata `ZCL_SD_POLICY_BASE`: `policy_name` abstrato + helpers protegidos. Confira que ela **não** implementa a interface.
4. Crie as três policies, uma por vez. Em cada uma: `INHERITING FROM zcl_sd_policy_base`, `INTERFACES zif_sd_delivery_policy`, `policy_name REDEFINITION`, e o `evaluate` com retornos antecipados do mais grave ao menos grave. Na de crédito, o limiar entra pelo construtor.
5. Crie o guard: lista de policies injetável, `create_default`, `evaluate` rodando todas e ficando com a pior severidade, `validate_context` subindo a exceção.
6. Por último o relatório: tela (`p_vkorg` obrigatório, `p_kkber`, `s_vbeln`), JOIN com `LEFT JOIN` onde ausência é informação, contagens agregadas, loop montando contexto, `TRY/CATCH` por linha, ALV pior-primeiro.
7. Rode o abaplint (`npx @abaplint/cli`) até 0 issues. Ele pega erro de sintaxe/parse sem sistema SAP — é o `ruff`/`flake8` deste mundo, não um compilador completo.

## Armadilhas que este projeto evita (e que caem em entrevista)

- **Regra dentro do relatório** (`FORM` gigante com `IF` de bloqueio): impossível testar, impossível reusar em outro programa/BAdI depois.
- **Policy lendo tabela standard**: acopla decisão a dado produtivo; teste vira integração.
- **Bloquear por ausência de dado** (sem limite = bloqueado): trava cliente novo e ninguém entende por quê.
- **`INNER JOIN` onde cadastro pode faltar**: o pedido some do relatório em silêncio.
- **Exceção para regra de negócio** (lançar `CX_` quando crédito estoura): quem chama não distingue defeito de decisão legítima.
- **Número mágico** (90% enterrado, severidade `2` solta): muda um lugar, quebra outro em silêncio.

## Limites honestos

Não executado em sistema SAP (sem sistema de prática ligado neste ambiente): validação é abaplint 0 issues + revisão estática. Mapeamento de área de crédito (`KKBER`) e limiares dependem de configuração/processo de cada cliente; em projeto real, bloqueio/liberação tem fluxo próprio do standard — este guard só enxerga e reporta, não grava nada. Próximo degrau: ABAP Unit testando exatamente estas classes com contexto montado à mão.
