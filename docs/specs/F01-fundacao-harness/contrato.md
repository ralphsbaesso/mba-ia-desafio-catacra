# F01 — Fundação e harness · Contrato

## Pré-requisitos de ambiente

- Linux ou macOS com Docker (com Compose v2), Git e `curl`. Nenhum Ruby no host.
- Porta 3000 livre.
- Avaliação feita em um **clone limpo** do commit avaliado, sem arquivo `.env` e sem o volume do projeto (`catraca_pgdata`) de execuções anteriores (`docker volume ls -q --filter label=com.docker.compose.project=catraca` vazio antes de começar).
- `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}` e `RUN="docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner"`.

## Itens verificáveis

**I-F01-01 — Subida com um comando**
Passo: no clone limpo, `./bin/up; echo "exit=$?"`.
Esperado: `exit=0`, sem pedir nenhuma entrada.

**I-F01-02 — Produto acessível**
Passo: `curl -s -o /dev/null -w "%{http_code}\n" $WEB/up` e `curl -s -o /dev/null -w "%{http_code}\n" $WEB/`.
Esperado: `200` nos dois. O HTML de `$WEB/` contém `Catraca`. `curl -s -w " %{http_code}\n" $WEB/nao-existe` responde `404` com uma página em português (**Página não encontrada**).

**I-F01-03 — Banco criado e seed executada**
Passo: `docker compose logs web | grep -i seed` e `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts ActiveRecord::Base.connection.select_value("select version()")'`.
Esperado: o log registra a seed concluída; a versão impressa começa com `PostgreSQL 19`.

**I-F01-04 — Fila de jobs ativa**
Passo: `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts SolidQueue::Process.count'`.
Esperado: número maior que zero.

**I-F01-05 — Somente os serviços previstos**
Passo: `docker compose ps --format '{{.Service}} {{.Status}}'`.
Esperado: exatamente `db` e `web`, ambos `healthy`. `docker compose port db 5432` não retorna porta publicada.

**I-F01-06 — Sem `.env` e sem chave de pagamento**
Passo: `ls -a | grep -c '^\.env$'` e `docker compose config | grep -iE 'stripe|pagarme|mercadopago|payment' | wc -l`.
Esperado: `0` e `0`. A subida do I-F01-01 ocorreu nessas condições.

**I-F01-07 — Gates**
Passo: `./bin/gates; echo "exit=$?"`.
Esperado: a saída mostra a execução do RuboCop, do Brakeman e dos testes (linha `N runs, M assertions, 0 failures, 0 errors`, com N ≥ 1) e termina com `exit=0`.

**I-F01-08 — Gates não afetam o produto no ar**
Passo: logo depois do I-F01-07, `curl -s -o /dev/null -w "%{http_code}\n" $WEB/up`.
Esperado: `200`.

**I-F01-09 — Derrubada**
Passo: `./bin/down; echo "exit=$?"`; depois `docker compose ps -q | wc -l`, `docker ps -q --filter label=com.docker.compose.project=catraca | wc -l` e `curl -s -m 3 -o /dev/null -w "%{http_code}\n" $WEB/up`.
Esperado: `exit=0`; `0` containers nos dois comandos; o `curl` falha na conexão (código `000`).

**I-F01-10 — Derrubar sem nada no ar**
Passo: `./bin/down; echo "exit=$?"` uma segunda vez.
Esperado: `exit=0`.

**I-F01-11 — Subir de novo**
Passo: `./bin/up; echo "exit=$?"`; depois `curl -s -o /dev/null -w "%{http_code}\n" $WEB/up` e `docker compose logs web | grep -i seed`.
Esperado: `exit=0`, `200`, e o log registra a seed concluída de novo, sem mensagem de erro na seed.

**I-F01-12 — AGENTS.md**
Passo: `grep -nE 'bin/up|bin/down|bin/gates' AGENTS.md` e leitura das seções.
Esperado: os três comandos aparecem; há uma seção de regras do projeto e um mapa dos artefatos citando `docs/PRD.md`, `docs/specs/`, `docs/state.json` e `docs/INDEX.md`. Todo caminho citado no mapa existe (`ls`).

**I-F01-13 — CLAUDE.md aponta para o AGENTS.md**
Passo: `cat CLAUDE.md`.
Esperado: referência explícita a `AGENTS.md`, sem duplicar o conteúdo.

**I-F01-14 — Estado e índice**
Passo: `docker run --rm -v "$PWD":/w -w /w node:lts node -e 'const s=require("./docs/state.json");console.log(Object.keys(s.features).join(","))'` (ou `node` do host) e `ls docs/INDEX.md`.
Esperado: `F01,F02,F03,F04,F05,F06,F07,F08,F09`; cada entrada tem `status` e `report`; `docs/INDEX.md` existe.

**I-F01-15 — Conexões dimensionadas**
Passo: `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts ActiveRecord::Base.connection_pool.size'` e `docker compose exec -T web printenv RAILS_MAX_THREADS`.
Esperado: `20` e `5`.

**I-F01-16 — Testes rodam sobre o código atual e só no banco de teste**
Passo: `printf 'require "test_helper"\nclass ZzProbeTest < ActiveSupport::TestCase\n  test("probe") { assert false }\nend\n' > test/zz_probe_test.rb; ./bin/test test/zz_probe_test.rb; echo "exit=$?"; rm test/zz_probe_test.rb`. Depois: `$RUN 'ActiveRecord::Base.connection.execute("create table trava_probe (id int)")'` e `docker compose run --rm -e RAILS_ENV=test web bin/rails test; echo "exit=$?"` (sem trocar a `DATABASE_URL`).
Esperado: no primeiro comando, `1 failures` e `exit` diferente de 0 (o arquivo recém-criado entrou na imagem). No segundo, a execução aborta com a mensagem da trava de banco de teste, `exit` diferente de 0, e `curl -s -o /dev/null -w "%{http_code}\n" $WEB/up` continua `200`. O banco da aplicação não foi tocado: `$RUN 'c = ActiveRecord::Base.connection; puts c.table_exists?("trava_probe"); c.execute("drop table trava_probe")'` imprime `true`.

**I-F01-17 — Dados persistem entre derrubar e subir**
Passo: antes do I-F01-09, `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'ActiveRecord::Base.connection.execute("create table harness_probe (id int)")'`. Depois do I-F01-11, `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'c = ActiveRecord::Base.connection; puts c.table_exists?("harness_probe"); c.execute("drop table harness_probe")'`.
Esperado: `true`.

**I-F01-18 — Comando avulso não toca no banco**
Passo: `docker compose run --rm web true 2>&1 | grep -ci seed`.
Esperado: `0`.

**I-F01-19 — Volume e ambiente por projeto**
Passo: `docker compose config --volumes`, `docker volume ls -q --filter label=com.docker.compose.project=catraca` e `COMPOSE_PROJECT_NAME=catraca-probe docker compose config | grep -c 'catraca-probe'`.
Esperado: `pgdata`; `catraca_pgdata`; número maior que zero (o nome do projeto, e com ele o volume, segue `COMPOSE_PROJECT_NAME`). `git check-ignore .env db/schema.rb` lista os dois, e ambos aparecem no `.dockerignore`.

**I-F01-20 — Saída limpa do runner**
Passo: `$RUN 'puts 1 + 1'`.
Esperado: exatamente `2`, sem linha de log.

## Mapeamento

| Critério do PRD | Itens |
|---|---|
| CA-F01-01 | I-F01-01, I-F01-02, I-F01-03, I-F01-04, I-F01-05, I-F01-15, I-F01-19, I-F01-20 |
| CA-F01-02 | I-F01-09, I-F01-10 |
| CA-F01-03 | I-F01-11, I-F01-17 |
| CA-F01-04 | I-F01-07, I-F01-08, I-F01-16, I-F01-18 |
| CA-F01-05 | I-F01-12, I-F01-13, I-F01-14 |
| CA-F01-06 | I-F01-06 |
