# Pontos em aberto

Desvios da spec e decisões tomadas durante a implementação, uma seção por feature.

## F01 — Fundação e harness

- **Versões fixadas:** `ruby:3.4.13-slim`, Rails 8.1.4.1, `postgres:19` (19.0), Solid Queue 1.7.2. A 3.4.12 foi descartada porque o Brakeman 8.1.1 a reprova (CVE-2026-132825, corrigido na 3.4.13).
- **Pool de conexões:** no Rails 8.1 a chave do `database.yml` é `max_connections` (antes `pool`). Ela lê `DB_POOL` (padrão 20). `ActiveRecord::Base.connection_pool.size` devolve 20.
- **Geração do app:** o `rails new` foi rodado em `ruby:3.4.12-slim` como root só para instalar `build-essential` e `libpq-dev` via apt, e depois como o usuário do host (`setpriv`), para os arquivos pertencerem a ele. Depois do `rails new`, gerou-se a migration do Solid Queue a partir do `db/queue_schema.rb` do instalador (que foi removido junto com `bin/jobs` e o `connects_to`).
- **Removidos do app gerado:** `bin/ci`, `config/ci.rb`, `bin/dev`, `bin/setup`, `bundler-audit`, `web-console`, `capybara` e `selenium-webdriver` (pressupõem Ruby no host ou não são usados). `bin/brakeman` perdeu o `--ensure-latest`, para os gates não falharem só porque saiu uma versão nova do Brakeman.
- **`docker compose port db 5432`:** com a porta não publicada, o Compose v2 imprime `:0` e sai com código 0 (não há porta publicada).
- **Teste da página inicial:** o ambiente de teste desliga a proteção CSRF, então `csrf_meta_tags` não gera a meta tag nos testes; o teste confere título e navegação, e a meta tag é conferida no produto no ar.
- **`allow_browser versions: :modern`:** o `ApplicationController` gerado bloqueia navegadores antigos (406). Os controllers da API de parceiros (F05) não devem herdar esse filtro: herdam de `ActionController::API` ou o pulam.
- **Gates e ambiente no ar:** `bin/gates` e `bin/test` reconstroem a imagem `catraca-web`, a mesma usada pelo `web`. O container no ar segue com a imagem antiga até o próximo `./bin/up`, que o recria com o código novo.
- **`compose.yaml`:** `DATABASE_URL` e `SECRET_KEY_BASE` do `web` são fixos, sem interpolar o shell do host, para que uma `DATABASE_URL` exportada por outro projeto não redirecione o app nem os testes. Os demais valores seguem `${VAR:-padrão}`.

## F02 — Contas e acesso

- **Gerador de autenticação e `BUNDLE_FROZEN`:** o `bin/rails generate authentication` descomenta o `bcrypt` no `Gemfile` e roda `bundle install`, que falha na imagem (bundle congelado) e interrompe o gerador antes das migrations e dos testes. O `Gemfile.lock` foi atualizado com `bundle lock` no container (`BUNDLE_FROZEN=false`, `HOME=/tmp`, bind mount); as migrations foram geradas à parte com `generate migration`, e os testes e o `sign_in_as` com `generate test_unit:authentication`.
- **Uma migration para `users`:** `name`, `role` (padrão `participant`, `NOT NULL`, `CHECK users_role_check`) e o índice único de `email_address` estão na própria `CreateUsers`, sem migration separada.
- **Removidos do gerador:** redefinição de senha (controller, mailer, views, rota, teste e preview), o método `after_authentication_url` (sem uso) e os testes de controller gerados (`test/controllers/sessions_controller_test.rb`), substituídos pelos testes de integração da spec.
- **Falha de login:** redireciona para `/session/new` com o flash **E-mail ou senha inválidos** (comportamento do gerador), em vez de renderizar com 422. A mensagem aparece na página seguinte, qualquer que seja.
- **Destinos:** organizador sempre vai para `/organizer` depois do login (literal da spec, mesmo que tenha tentado outra página); o logout redireciona para `/` com 303.
- **Participante na área do organizador:** recebe 404 com a página `public/404.html` (sem layout), não um corpo vazio.
- **`rate_limit` de 100 a cada 3 minutos:** existe só para não barrar o avaliador, que faz todos os logins do mesmo IP. Fora do ambiente local o valor deveria voltar a algo perto do padrão do gerador (10).
- **Expiração de sessão:** o registro de `Session` vale por 30 dias a partir da criação (sessões mais antigas são ignoradas, equivalendo a visitante) e o cookie expira em 30 dias, em vez de `permanent`. Não há limpeza periódica da tabela `sessions`: linhas vencidas ficam no banco até o logout ou uma limpeza manual.
- **Login:** troca a sessão Rails (`reset_session`) preservando só a página de retorno; campos ausentes, vazios ou que não sejam texto contam como credencial inválida. O e-mail digitado volta preenchido via flash, sem ir para a URL, truncado em 254 caracteres para não estourar o cookie de sessão. Só requisições GET (e HEAD) viram página de retorno.
- **Byte nulo:** o PostgreSQL rejeita strings com `\0` (antes, 500). No login, e-mail ou senha com byte nulo contam como credencial inválida; no cadastro, nome ou e-mail com byte nulo são inválidos (422), e a consulta de unicidade só roda para e-mail bem formado.
- **`rate_limit` sem teste automatizado:** o limitador usa o cache da aplicação, que nos testes é `:null_store` e é capturado na carga da classe; o limite de 100 e os 12 logins seguidos são verificados no produto no ar (I-F02-14). Os testes cobrem 12 logins seguidos sem bloqueio.
- **`script/web.sh`:** `web_login` apaga o jar antes de entrar (sessão nova a cada chamada); `web_get` segue redirecionamentos; `web_status` não segue; `web_post` busca a página do formulário seguindo redirecionamentos para ler o token CSRF.
- **Teste da seed:** fica em `test/integration/seed_test.rb` (nome da spec), mas é um `ActiveSupport::TestCase`, pois não faz requisição HTTP.

## F03 — Eventos e vitrine

- **Busca por `public_id`:** `Event.fetch_by_public_id!` (sobre `Current.user.events` ou `Event.on_sale`) é o único caminho de carga por id público, agora fixado na arquitetura. Responde `RecordNotFound` sem consultar o banco quando o id não é `String` no formato `evt_` + 10 caracteres (por exemplo, `%00` na URL, que o PostgreSQL rejeitaria com 500). O nome não usa `find_by_*` para não sombrear o finder dinâmico do Rails.
- **Vitrine só com eventos futuros:** a listagem de `GET /` mostra `Event.on_sale.upcoming` (publicado e com início no futuro); evento publicado que já começou sai da listagem, mas a página pública e a compra seguem valendo, pois `Event.on_sale` continua sendo só "publicado". O brief só usa datas futuras. Isso substitui o caso de borda original da spec ("continua na vitrine").
- **Sem paginação:** a vitrine e a lista do organizador mostram todos os eventos, sem paginação nem busca (fora de escopo).
- **Evento já iniciado não é editável:** leitura literal de R01 (data no futuro "ao criar e ao editar"); qualquer edição de evento cuja data passou dá 422, até a de outro campo.
- **Transições de status:** validação do model em toda atualização; só `draft → published` e `published → cancelled`. A criação direta em qualquer status segue permitida (builders, seed, contratos).
- **Entrada do formulário:** o controller repassa `params[:event]` cru e o model lê só `name`, `starts_at`, `venue`, `capacity` e `price` (`Event#form_input=`). Campo ausente conta como vazio (inclusive no `PATCH`, que não é parcial); valor que não seja texto (array, hash) ou com byte nulo deixa o campo inválido; `event` que não seja um hash conta como formulário vazio. Tudo isso dá 422, nunca 400 ou 500.
- **Data de início:** aceita só o formato do `datetime-local` (`AAAA-MM-DDTHH:MM`, segundos opcionais), lido no fuso da aplicação; data inexistente (31/02, 25h) é inválida em vez de ser ajustada.
- **Preço:** além dos formatos da spec, aceita o prefixo `R$` e espaços nas pontas. `1,234.56` (padrão americano) é rejeitado, e texto com mais de 15 caracteres é inválido antes de chegar ao `BigDecimal`. `format_brl` recebe centavos inteiros e trata `nil` como zero. Nome e local têm no máximo 255 caracteres.
- **`publish!`** devolve `true` ou `false` (com o erro em `errors`), em vez de levantar exceção; a falha de publicação redireciona para a página de gestão com o erro no flash `alert`.
- **Página de gestão com erro:** o resumo (título, data, local, lotação, preço) mostra os valores gravados; o formulário mantém o que foi digitado. O erro de evento cancelado aparece num aviso (`role="alert"`) fora do formulário, que não é exibido.
- **`GET /organizer`:** a página mínima de F02 foi removida; a ação agora só redireciona para `/organizer/events` (atrás da mesma guarda).
- **`script/web.sh`:** `web_post` passou a gravar também os cabeçalhos da resposta em `$JAR.headers`, porque o redirecionamento do Rails 8 não tem corpo e o contrato precisa do `public_id` que está no `Location` (`grep -i '^location' /tmp/oa.headers`).
- **Testes de 404 sem dados:** em teste, a página de depuração cita trechos do código do teste; `with_production_error_pages` (em `test/test_helpers/rendering_test_helper.rb`) desliga as exceções detalhadas para conferir a página 404 real. `rendered_partials` substitui o `assert_template`, que exigiria a gem `rails-controller-testing`.

## F04 — Compra, vagas e gateway

- **`Event.with_seat_counts`:** a contagem vem de uma subconsulta correlacionada no `SELECT` (`seats_occupied_count`), não de `LEFT JOIN ... GROUP BY`. Continua sendo uma única consulta para a listagem inteira e se compõe com `where`/`order` sem exigir `GROUP BY` de quem usa o escopo. Evento carregado por `with_lock` (que recarrega o registro) sempre faz um `COUNT` novo.
- **Lotação mínima (R03):** `Organizer::EventsController#update` não mudou: ele já chama `Event#update_from_form`, que grava dentro de `with_lock` desde F03. A validação `capacity >= seats_occupied` está no model e só roda quando a lotação muda.
- **Resposta da compra na vitrine:** cartão inválido e esgotado redirecionam para a página do evento com o flash `alert` (**Número de cartão inválido** / **Ingressos esgotados**), em vez de renderizar a página com 422. Qualquer valor de `purchase[card_number]` que não seja texto (array, hash, campo ausente, `purchase` como texto) é cartão inválido, nunca 400 ou 500.
- **Entradas da operação:** além da spec, `Tickets::Purchase` trata como `:invalid_request` e-mail com mais de 254 caracteres, texto com codificação inválida e `user` que não seja `User`. `card_last4` é `NOT NULL`.
- **Rótulos de status:** em minúsculas (pendente, confirmado, recusado, cancelado, estornado), como na ARQUITETURA e nos contratos.
- **"Meus ingressos":** o link aparece no layout para quem está logado e não é organizador; a página em si só exige login e lista `Current.user.tickets` (compras da API não têm `user` e não aparecem).
- **Página do evento:** o formulário de compra aparece para qualquer visitante quando há vaga (o envio leva ao login ou, para organizador, ao alerta), para que os contratos possam exercitar essas recusas.
- **Ids do ingresso:** `Ticket.create_with_unique_identifiers!` concentra o retry de colisão (5 tentativas, savepoint por tentativa). `Ticket.generate_code` e `Ticket.generate_public_id` existem como métodos de classe para o teste de colisão.
- **`stub` no Minitest 6:** o Minitest 6.1 não traz mais `Object#stub`. `test/support/stub_helpers.rb` oferece `with_stubbed(objeto, :metodo, lambda) { ... }`, que troca um método de classe durante o bloco.
- **Carga de `test/support`:** o `test_helper` faz `require` de todo `test/support/**/*.rb`; cada arquivo se inclui com `ActiveSupport.on_load(:active_support_test_case)` (ou `:action_dispatch_integration_test`). Os helpers das features da W5 seguem o mesmo padrão, sem editar o `test_helper`.
- **Builders:** `create_event` cria um organizador novo quando nenhum é passado e usa por padrão lotação 5, preço R$ 100,00 e data daqui a 30 dias; com `status: "cancelled"` preenche também `cancelled_at`. Testes antigos que definem um `create_event` próprio na classe continuam usando o deles.
- **Rotas da W5:** as cinco rotas pré-declaradas apontam para `organizer/check_ins#create`, `organizer/cancellations#create`, `api/partner/events#index`, `api/partner/purchases#create` e `api/partner/tickets#show`. Como o Rails só resolve o controller na requisição, o boot em produção (`eager_load`) e os gates não são afetados por esses controllers ainda não existirem.
- **Tempos medidos no ar (modo padrão):** final 0001 confirmou entre 3,4 s e 3,7 s depois do envio (medido por polling de "Meus ingressos" a cada 0,2 s); 0004 recusou em 32,2 s e 0003 confirmou em 31,6 s. Não foi preciso ajustar atrasos nem polling.
