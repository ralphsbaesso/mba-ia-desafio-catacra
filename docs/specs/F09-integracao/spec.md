# F09 — Integração e fluxo do avaliador · Spec

Wave W6, na `main`, depois do último merge da W5. Decisões compartilhadas: [../ARQUITETURA.md](../ARQUITETURA.md). Critérios: [PRD](../../PRD.md), seção F09.

## Objetivo

Provar que as features funcionam quando se encontram: automatizar o Fluxo do avaliador de [challenge.md](../../challenge.md), repetir a rajada concorrente contra o app no ar, corrigir as regressões que aparecerem e fechar a entrega (README, índice e estado).

## Regras cobertas

R07 (rajada), R10, R11 e R12 no encontro entre F05, F06, F07 e F08; indiretamente todas as demais, pelo fluxo completo.

## Consome

| De | Interface |
|---|---|
| F05 | as três rotas de `/api/partner` |
| F06 | `POST /organizer/events/:public_id/check_ins` (`check_in[code]`) e as mensagens de R10 em `#check-in-result` |
| F07 | `POST /organizer/events/:public_id/cancellation`, `Events::Cancel` |
| F08 | bloco do painel, com os atributos `data-dashboard` |
| F01–F04 | harness, contas da seed, eventos, compra e gateway |

## Provê

- `test/integration/evaluator_flow_test.rb`: passos 2 a 16 do Fluxo do avaliador, dentro de `./bin/gates`.
- `bin/burst` (criado em F05, consolidado aqui): rajada do passo 15, repetida em eventos novos, contra o app no ar.
- `README.md` final, `docs/INDEX.md` e `docs/state.json` atualizados.
- Relatório da execução manual do fluxo em clone limpo.

## Decisões técnicas

1. **Teste de fluxo é um `ActionDispatch::IntegrationTest` único**, com um método por bloco de passos (2–4, 5–8, 9–11, 12–14, 15, 16) e ajudantes para login por perfil, criação de evento pela interface, compra pela API, leitura do painel por `data-dashboard` e leitura do resultado do check-in em `#check-in-result` (a página de evento cancelado também traz o aviso **Este evento foi cancelado**, que não pode ser confundido com o resultado **Evento cancelado**). Usa só HTTP: nenhuma chamada direta a operações de domínio para montar estado. A única exceção é executar o `GatewayResponseJob` de um ingresso (`perform_enqueued_jobs` ou `perform_now`), que faz o papel da passagem do tempo do gateway.
2. **Tempo do gateway no teste.** `GATEWAY_DELAY_SCALE=0` e adaptador de fila de teste. O teste decide quando cada resposta "chega": executa o job de um ingresso específico para simular cartão rápido e deixa o do cartão lento enfileirado até depois do passo seguinte (ex.: T5 só é executado depois do cancelamento de E3). Nenhum `sleep`.
3. **Passo 15 no teste é sequencial**: 30 compras, 5 respostas `202` e 25 `409`, painel com Confirmados 5 depois dos jobs. A simultaneidade real é provada por `bin/burst` e pelos testes com threads de F04 e F05.
4. **`bin/burst [rodadas]`** (padrão 5). Bash, `curl` e `docker compose exec`; roda no host sem Ruby. Em cada rodada: cria e publica um evento novo de lotação 5 com `bin/rails runner` no container `web`, dispara as 30 compras com `xargs -P 30` (mesmo comando do passo 15), imprime a contagem por código HTTP e, depois das rodadas, confere no banco que cada evento tem exatamente 5 ingressos `confirmed` e 0 vagas. Qualquer rodada diferente de 5 × `202` e 25 × `409` encerra com código 1. Qualquer resposta `5xx` também encerra com código 1. Lê `WEB` e `PARTNER_API_KEY` do ambiente; sem eles, usa a porta publicada pelo Compose e a chave do container `web` em execução. Recusa (código 1) `API` que não seja o ambiente local deste checkout, onde os eventos são criados. A espera pelas confirmações é um laço de até 60 segundos (encerra assim que todas conferem). Ao sair, com sucesso ou falha, cancela (`Events::Cancel`) os eventos da rajada, identificados por um marcador único da execução no nome: eles ficam cancelados, fora da vitrine e da listagem da API.
5. **Regressões.** Falha encontrada no teste de fluxo, na rajada ou na execução manual é corrigida nesta feature, com teste que a reproduz, e anotada no relatório.
6. **README.** Seções na ordem: Detalhes do projeto (propósito e stack), Como rodar, Endereços, Credenciais, Mapa dos artefatos (com os links dos PRs da wave paralela), Decisões (stack, R07 sob concorrência, resposta assíncrona do gateway, isolamento da avaliação) e, por último, uma nota curta dizendo que é um desafio de curso, com link para `docs/INDEX.md`.
7. **Estado e índice.** `docs/state.json` lista as nove features com `status` e o caminho do relatório mais recente; `docs/INDEX.md` aponta para PRD, arquitetura, pasta de cada feature, tasks, estado e pontos em aberto.
8. **Execução manual em clone limpo.** Com o ambiente de desenvolvimento derrubado, clonar a `main` em pasta vazia, rodar `./bin/up` e percorrer os passos 1 a 17 com os tempos reais do gateway. É feita pelo avaliador independente e vira o relatório da feature.

## Arquivos principais

- `test/integration/evaluator_flow_test.rb`, `test/support/` (ajudantes do fluxo, ao lado dos construtores de F04)
- `bin/burst`
- `README.md`, `AGENTS.md` (cita `bin/burst`), `docs/INDEX.md`, `docs/state.json`

## Casos de borda

- `bin/burst` com o app fora do ar: mensagem clara e código 1, sem criar evento.
- Rodadas seguidas não podem reutilizar evento: cada uma cria o seu.
- Check-in de ingresso da API e de ingresso da vitrine no mesmo evento se comportam igual.
- Evento cancelado com ingresso que já tinha check-in: painel mostra Check-ins 0 e o ingresso em Estornados.
- Clone limpo sem imagens em cache: a subida pode demorar, mas não exige passo extra.

## Fora de escopo

- Teste de navegador (Selenium, Playwright); o fluxo é exercitado por HTTP.
- Teste de carga além da rajada do passo 15.
- Funcionalidade nova de produto: F09 só integra, corrige e documenta.
