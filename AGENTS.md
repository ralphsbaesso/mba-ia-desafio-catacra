# AGENTS.md — Catraca

Guia de entrada para quem trabalha no repositório (pessoas e agentes). Detalhes de arquitetura ficam em [docs/specs/ARQUITETURA.md](docs/specs/ARQUITETURA.md); aqui ficam os comandos, as regras e o mapa.

## Stack

- Ruby 3.4.13 (imagem `ruby:3.4.13-slim`), Rails 8.1.4.1, PostgreSQL 19 (imagem `postgres:19`).
- Solid Queue dentro do Puma, no mesmo banco da aplicação.
- Tudo roda em Docker Compose (serviços `db` e `web`). O host só precisa de Docker e Git; nenhum comando exige Ruby no host.
- Node.js é pré-requisito só da máquina do avaliador: nenhum comando do repositório o usa, exceto verificações opcionais dos contratos (que também podem rodar com `docker run node:lts`).
- Os comandos dos contratos supõem `bash` (por exemplo, `$RUN '...'` depende da divisão de palavras do bash; no zsh, rode-os dentro de `bash -c` ou de um script bash).

## Comandos

| Comando | O que faz |
|---|---|
| `./bin/up` | Constrói a imagem e sobe `db` e `web`; só retorna com os dois saudáveis. Produto em `http://localhost:3000` (porta por `WEB_PORT`). |
| `./bin/down` | Derruba os containers e mantém o volume do Postgres. `./bin/down --volumes` apaga também os dados. |
| `./bin/gates` | Constrói a imagem com o código atual e roda, em sequência, RuboCop, Brakeman e os testes. Para no primeiro erro. Não depende do produto no ar nem o afeta. |
| `./bin/test [caminhos]` | Roda `bin/rails test` (todos os testes ou os caminhos dados) no banco `catraca_test`. É a única forma de rodar testes. |
| `./bin/burst [rodadas]` | Com o produto no ar (`./bin/up`): por rodada (padrão 5), cria um evento novo de lotação 5 e dispara 30 compras simultâneas pela API; exige 5 × `202`, 25 × `409` e os 5 ingressos confirmados (código 0), e ao sair cancela os eventos que criou. Só roda contra o ambiente local deste checkout. |

Rodar código na aplicação no ar (saída limpa, sem log):

```bash
RUN="docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner"
$RUN 'puts SolidQueue::Process.count'
```

Gerar arquivos no host (generators), com os arquivos pertencendo ao usuário do host. O bind mount expõe o código do host no lugar do código da imagem; `--no-deps` evita subir o banco, que os generators não usam:

```bash
docker compose run --rm --no-deps --user "$(id -u):$(id -g)" -v "$PWD":/rails web bin/rails generate migration AddFooToBars foo:string
```

## Regras do projeto

- Documentação e textos de interface em português; código, nomes e comentários em inglês.
- Regra de negócio fica em `app/services` e nos modelos, nunca em controller.
- Toda mudança vem com teste. Testes rodam só por `./bin/test` ou `./bin/gates`, sempre no banco `_test`.
- O banco é construído só por migrations (`db:create db:migrate`); `db/schema.rb` não é versionado.
- A seed (`db/seeds.rb`) roda a cada subida e precisa ser idempotente.
- As tabelas do Solid Queue vêm de uma migration própria (`db/migrate/*_create_solid_queue_tables.rb`). Ao atualizar a gem `solid_queue`, compare o schema da nova versão (`lib/generators/solid_queue/install/templates/db/queue_schema.rb` da gem) com as tabelas atuais e crie uma migration nova com as diferenças; nunca edite a migration já aplicada.
- O número completo do cartão nunca é gravado nem logado.
- Quem implementa uma feature não a avalia: a avaliação contra o contrato é feita por um agente de contexto separado.
- Relatório de avaliação commitado nunca é alterado; nova rodada gera arquivo novo.
- Commits sem linha de coautor.
- A `main` não tem `.env`; o produto sobe sem ele e sem nenhuma chave de pagamento.

## Relatórios de avaliação

- **Quem escreve:** um agente de contexto separado do implementador, que exercita o contrato da feature com o produto no ar.
- **Caminho:** `docs/specs/<pasta da feature>/relatorios/AAAA-MM-DD-HHMM-<sha curto>.md`.
- **Cabeçalho:** data e hora, commit avaliado, branch, ferramenta, modelo e veredito geral (aprovado ou reprovado).
- **Corpo:** tabela com uma linha por item do contrato: item, veredito (aprovado ou reprovado) e evidência (comando e saída, resposta HTTP ou trecho da página).
- **Imutável:** item reprovado volta para correção e a nova rodada gera um arquivo novo.
- **Estado:** `docs/state.json` aponta para o relatório mais recente de cada feature e é atualizado em commit separado do relatório.

## Wave paralela (W5: F05, F06, F07, F08)

Concluída: os PRs #1 a #4 foram mergeados na `main`. As regras abaixo ficam como registro de como ela foi feita.

- Uma branch e um worktree por feature, todas saindo do mesmo commit da `main`.
- Cada worktree tem um `.env` local (ignorado pelo git e pelo build) com `COMPOSE_PROJECT_NAME=catraca-f0x` e `WEB_PORT=300x` (F05 em 3005, F06 em 3006, F07 em 3007, F08 em 3008). O Compose lê esse arquivo em todo comando, então `bin/up`, `bin/down`, `bin/test`, `bin/gates` e `docker compose exec` apontam para o ambiente do próprio worktree.
- Todas as branches fazem o primeiro commit antes de qualquer uma fazer o último.
- Nenhum merge antes de as quatro estarem aprovadas.
- Integração por merge commit, sem squash e sem rebase.
- As branches não editam `config/routes.rb`, `test/test_helper.rb`, `test/support/builders.rb`, `docs/state.json` nem `docs/INDEX.md`. Estado e índice são atualizados só na `main`, pelo orquestrador.

## Mapa dos artefatos

| Caminho | Conteúdo |
|---|---|
| `README.md` | Como rodar, endereços, credenciais, mapa dos artefatos, PRs da wave paralela e decisões |
| `docs/PRD.md` | Produto, features, waves e critérios de aceite |
| `docs/challenge.md` | Enunciado do desafio |
| `docs/specs/ARQUITETURA.md` | Decisões compartilhadas por todas as features |
| `docs/specs/` | Uma pasta por feature com `spec.md`, `plano.md`, `contrato.md` e `relatorios/` |
| `docs/tasks/` | Uma task por feature (`pending/` e `done/`) |
| `docs/state.json` | Estado de cada feature e relatório mais recente |
| `docs/INDEX.md` | Índice da documentação |
| `docs/pontos-em-aberto.md` | Resumo para revisão humana, desvios da spec e decisões tomadas na implementação |
| `compose.yaml`, `Dockerfile` | Ambiente Docker (`db` e `web`) |
| `bin/` | `up`, `down`, `gates`, `test`, `burst` e `docker-entrypoint` |
| `app/`, `config/`, `db/`, `test/` | Aplicação Rails, configuração, migrations e seed, testes |
| `test/integration/evaluator_flow_test.rb` | Passos 2 a 16 do Fluxo do avaliador, dentro dos gates |
| `script/web.sh` | Funções de shell (`web_login`, `web_get`, `web_status`, `web_post`) para exercitar a interface por `curl` nos contratos |
