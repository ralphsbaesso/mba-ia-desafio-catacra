# F02 — Contas e acesso · Contrato

## Pré-requisitos de ambiente

- Docker, Git e `curl`; nenhum Ruby no host. Aplicação no ar com `./bin/up` a partir do commit avaliado.
- `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}`.
- Contas da seed (senha `catraca123`): `organizador.a@catraca.test`, `organizador.b@catraca.test`, `participante@catraca.test`.
- Funções auxiliares: `source script/web.sh`. Cada "jar" é um arquivo de cookies (uma sessão de navegador).
  - `web_login JAR EMAIL SENHA` imprime o status HTTP do `POST /session`;
  - `web_get JAR CAMINHO` imprime o corpo; `web_status JAR CAMINHO` imprime só o status;
  - `web_post JAR PÁGINA_DO_FORM CAMINHO campo=valor...` imprime o status e grava o corpo em `$JAR.body`.
- Os itens também podem ser feitos no navegador; o resultado esperado é o mesmo.
- `N=$(date +%s)` gera um sufixo único para e-mails de teste.

## Itens verificáveis

**I-F02-01 — Cadastro de participante**
Passo: `web_post /tmp/p1 /registration/new /registration "user[name]=Ana Teste" "user[email_address]=ana$N@example.com" "user[password]=segredo123"`; depois `web_get /tmp/p1 /`.
Esperado: redirecionamento (`302` ou `303`) para `/`; a página inicial mostra `Ana Teste` e o botão `Sair`.

**I-F02-02 — Cadastro inválido é rejeitado com mensagem**
Passo: repetir o I-F02-01 em jars novos com (a) o mesmo e-mail, (b) `user[email_address]=sem-arroba`, (c) `user[name]=` vazio, (d) `user[password]=` vazio.
Esperado: em todos, status `422`, o corpo traz uma mensagem de erro no campo correspondente e nenhuma conta é criada (o total de `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts User.count'` não muda).

**I-F02-03 — Conta criada é sempre participante**
Passo: `web_post /tmp/p2 /registration/new /registration "user[name]=Mal" "user[email_address]=mal$N@example.com" "user[password]=segredo123" "user[role]=organizer"`; depois `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner "puts User.find_by(email_address: 'mal$N@example.com').role"` e `web_status /tmp/p2 /organizer`.
Esperado: `participant` e `404`.

**I-F02-04 — Não há cadastro de organizador**
Passo: `docker compose exec -T web bin/rails routes | grep -iE 'registration|organizer'` e leitura de `$WEB/registration/new`.
Esperado: só existem `new` e `create` de `registration`; o formulário não tem campo de papel.

**I-F02-05 — Entrar**
Passo: `web_login /tmp/s1 participante@catraca.test catraca123`; depois `web_get /tmp/s1 /`.
Esperado: redirecionamento; a página mostra `Participante Seed` e `Sair`. O login é feito por `curl` em HTTP puro: o cookie de sessão é aceito e reenviado sem `secure`.

**I-F02-06 — Credencial errada**
Passo: `web_login /tmp/s2 participante@catraca.test errada` e `web_login /tmp/s3 naoexiste@example.com catraca123`; ler o corpo da página seguinte.
Esperado: nos dois casos a mensagem é exatamente **E-mail ou senha inválidos** e `web_get JAR /` continua mostrando `Entrar`.

**I-F02-07 — Sair**
Passo: `web_post /tmp/s1 / /session _method=delete`; depois `web_get /tmp/s1 /`.
Esperado: redirecionamento; a página mostra `Entrar` e não mostra `Participante Seed`.

**I-F02-08 — Área do organizador: visitante**
Passo: `curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" $WEB/organizer`.
Esperado: `302` (ou `303`) para `$WEB/session/new` (a URL pode trazer `?return_to=…`).

**I-F02-09 — Área do organizador: participante**
Passo: `web_login /tmp/s4 participante@catraca.test catraca123`; `web_status /tmp/s4 /organizer`; `web_get /tmp/s4 /organizer`.
Esperado: `404`; o corpo não contém `Área do organizador`.

**I-F02-10 — Área do organizador: organizador**
Passo: `web_login /tmp/oa organizador.a@catraca.test catraca123`; `web_status /tmp/oa /organizer`. Repetir com `organizador.b@catraca.test` em `/tmp/ob`.
Esperado: `200`, ou `302`/`303` para `/organizer/events` (a partir de F03 a rota redireciona para a lista), nos dois.

**I-F02-11 — Seed idempotente**
Passo: `docker compose exec -T web bin/rails db:seed; echo "exit=$?"` duas vezes; depois `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts User.group(:role).count.sort.to_h'` (descontando as contas criadas nos itens anteriores: filtrar por `email_address LIKE "%@catraca.test"`).
Esperado: `exit=0` nas duas; entre os e-mails `@catraca.test` há exatamente 2 `organizer` e 1 `participant`.

**I-F02-12 — Credenciais sobrevivem a derrubar e subir**
Passo: `./bin/down && ./bin/up`; depois `web_login` com as três contas da seed, cada uma em um jar novo, e `web_get JAR /`.
Esperado: `./bin/up` termina com código 0 e as três contas entram (a página mostra o nome de cada uma).

**I-F02-13 — Testes automatizados da feature**
Passo: `./bin/test test/models/user_test.rb test/integration/registration_test.rb test/integration/session_test.rb test/integration/organizer_access_test.rb test/integration/seed_test.rb`.
Esperado: `0 failures, 0 errors`.

**I-F02-14 — Logins repetidos não são bloqueados**
Passo: `for i in $(seq 12); do web_login /tmp/rl$i participante@catraca.test catraca123; done`; depois `web_get /tmp/rl12 /`.
Esperado: os 12 logins redirecionam com sucesso (nenhum `429`) e a página mostra `Participante Seed`.

## Mapeamento

| Critério do PRD | Itens |
|---|---|
| CA-F02-01 | I-F02-01, I-F02-02, I-F02-13 |
| CA-F02-02 | I-F02-05, I-F02-06, I-F02-07, I-F02-14 |
| CA-F02-03 | I-F02-11, I-F02-13 |
| CA-F02-04 | I-F02-03, I-F02-04 |
| CA-F02-05 | I-F02-08, I-F02-09, I-F02-10 |
| CX-01 | I-F02-05, I-F02-10, I-F02-12 |
