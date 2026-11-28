# F09 — Integração e fluxo do avaliador · Contrato

Avaliado na `main`, com todas as features integradas.

## Pré-requisitos

- Clone limpo da `main` em pasta vazia; nenhum outro ambiente do projeto no ar. Host só com Docker, Git, Node.js e `curl`.
- `./bin/up` executado nesse clone.
- `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}`, `API=${API:-$WEB}`, `KEY=catraca-partner-key-dev`.
- Contas da seed (ver README): organizador A, organizador B e participante.
- Itens I-F09-04 a I-F09-08 usam os tempos reais do gateway e seguem em sequência.

## Itens verificáveis

**I-F09-01 — Fluxo automatizado nos gates.** `./bin/gates`.
Esperado: código 0, com `test/integration/evaluator_flow_test.rb` executado sem falhas nem testes pulados.

**I-F09-02 — Rajada repetida.** `./bin/burst` (padrão de 5 rodadas).
Esperado: cinco rodadas, cada uma em evento novo, cada uma com exatamente 5 respostas `202` e 25 `409`, nenhuma `5xx`, e 5 ingressos confirmados; código de saída 0. Ao final, os eventos da rajada estão cancelados: nenhum aparece na vitrine nem em `GET $API/api/partner/events`. Com `API` apontando para outro endereço que não o ambiente local (por exemplo `API=http://example.com:3000 ./bin/burst 1`), o script recusa com código 1 sem criar evento.

**I-F09-03 — README.** `grep -n "^## " README.md`.
Esperado: seções Detalhes do projeto, Como rodar, Endereços, Credenciais, Mapa dos artefatos e Decisões; nota final de desafio de curso com link para `docs/INDEX.md`. Endereços, credenciais e chave do README funcionam no app (login dos três perfis e um `curl` autenticado com `200`).

**I-F09-04 — Compras da API valem no painel e no check-in (CX-16, CX-17).** Como A, crie e publique E (lotação 3, R$ 50,00). Compre pela API com o cartão `4000000000000001` e anote `code`:

```bash
curl -s -X POST "$API/api/partner/events/$E/purchases" -H "X-Api-Key: $KEY" \
  -H "Content-Type: application/json" -d '{"buyerEmail":"f09@example.com","cardNumber":"4000000000000001"}'
```

Esperado: `202`; em até 5 segundos o painel de E mostra Confirmados 1, Check-ins 0, Vagas disponíveis 2, Receita R$ 50,00. O check-in do `code` resulta em **Entrada liberada** (lida em `#check-in-result`); o painel passa a Check-ins 1 e Confirmados 1; a consulta do ingresso pela API traz `"checkedIn": true`.

**I-F09-05 — Preparação do cancelamento.** Como A, crie e publique E3 (lotação 5, R$ 50,00). Compre pela API com `4000000000000003` (T5) e logo depois com `4000000000000001` (T6, código C6). Espere T6 ficar `confirmed`.
Esperado: T5 `pending`, T6 `confirmed`, `availableSeats` 3 na listagem.

**I-F09-06 — Cancelado sai da API e transiciona ingressos (CX-13, CX-16).** Antes de 30 segundos da compra de T5, cancele E3 na página de gestão. Em seguida:

```bash
curl -s -H "X-Api-Key: $KEY" "$API/api/partner/events"
curl -s -o /dev/null -w "%{http_code}\n" -X POST "$API/api/partner/events/$E3/purchases" -H "X-Api-Key: $KEY" \
  -H "Content-Type: application/json" -d '{"buyerEmail":"x@example.com","cardNumber":"4000000000000001"}'
curl -s -H "X-Api-Key: $KEY" "$API/api/partner/tickets/$T5"; curl -s -H "X-Api-Key: $KEY" "$API/api/partner/tickets/$T6"
```

Esperado: E3 fora da listagem e da vitrine; compra `404` com `event_not_available`; em até 10 segundos, T5 `cancelled` e T6 `refunded`. Passados 45 segundos da compra de T5, T5 continua `cancelled`.

**I-F09-07 — Check-in em evento cancelado (CX-14).** No check-in de E3, informe C6.
Esperado: o bloco de resultado do check-in (`#check-in-result`) mostra exatamente **Evento cancelado**; o aviso fixo da página (**Este evento foi cancelado**) não conta como resultado. A página de gestão de E3 não permite editar.

**I-F09-08 — Painel depois do cancelamento (CX-15).** Abra o painel de E3.
Esperado: Confirmados 0, Pendentes 0, Check-ins 0, Vagas disponíveis 0, Receita R$ 0,00, Estornados 1.

**I-F09-09 — Fluxo do avaliador completo.** Percorra os passos 1 a 17 de [challenge.md](../../challenge.md) neste clone, com os tempos reais.
Esperado: todas as verificações de cada passo conferem; a evidência de cada passo fica no relatório.

**I-F09-10 — PRs da wave paralela.** Com `REPO=<dono>/<repositório>` e os quatro números de PR listados no README:

```bash
for n in <n1> <n2> <n3> <n4>; do
  curl -s "https://api.github.com/repos/$REPO/pulls/$n" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const p=JSON.parse(s);console.log(p.number,p.merged)})'
  curl -s "https://api.github.com/repos/$REPO/pulls/$n/commits?per_page=100" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const d=JSON.parse(s).map(c=>c.commit.committer.date).sort();console.log(" primeiro",d[0],"ultimo",d[d.length-1])})'
done
```

Esperado: os quatro PRs (F05 a F08) com `true` (mergeados), e o primeiro commit de cada um anterior ao último commit de cada um dos outros. Alternativa com a GitHub CLI: `gh pr view <n> --json state,commits`.

**I-F09-11 — Estado e índice.**

```bash
node -e 'const s=require("./docs/state.json");const fs=require("fs");const f=Object.entries(s.features).filter(([id])=>id!=="F09").map(([,x])=>x);
console.log(Object.keys(s.features).length, f.every(x=>x.status==="done"), f.every(x=>fs.existsSync(x.report)))'
```

Esperado: `9 true true` (nove features no arquivo; F01 a F08 concluídas, cada uma com o relatório mais recente existente). F09 fica de fora desta conta porque, no commit avaliado, o relatório dela é justamente o que está sendo escrito: o estado de F09 passa a `done`, apontando para esse relatório, no commit de fechamento que vem logo depois, quando o mesmo comando sem o filtro também imprime `9 true true`. Todo link relativo de `docs/INDEX.md` e do mapa do README aponta para arquivo existente. Cada relatório aparece em um único commit (`git log --format=%h -- <relatório>` com uma linha).

**I-F09-12 — Derrubar e subir de novo.** `./bin/down`, depois `docker ps -q --filter label=com.docker.compose.project=catraca | wc -l` e `curl -s -m 3 $WEB/up`; depois `./bin/up`.
Esperado: `0` containers do projeto e nenhuma resposta na porta 3000; a nova subida termina sem erro e as três contas da seed fazem login.

**I-F09-13 — Cartão não vaza no log.** Depois de I-F09-02 e I-F09-04 a I-F09-06 (e antes de I-F09-12): `docker compose logs web | grep -c 4000000000000001`.
Esperado: `0`.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F09-01 | I-F09-01, I-F09-09, I-F09-12 |
| CA-F09-02 | I-F09-02, I-F09-13 |
| CA-F09-03 | I-F09-03, I-F09-10, I-F09-11 |
| CX-13 | I-F09-05, I-F09-06 |
| CX-14 | I-F09-07 |
| CX-15 | I-F09-08 |
| CX-16 | I-F09-04, I-F09-06, I-F09-08 |
| CX-17 | I-F09-04 |
