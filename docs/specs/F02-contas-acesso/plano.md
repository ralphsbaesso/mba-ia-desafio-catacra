# F02 — Contas e acesso · Plano

1. **Rodar o gerador de autenticação** no container e remover o que é de redefinição de senha.
   Liberar a vitrine com `allow_unauthenticated_access` no `EventsController`. O gerador roda com bind mount (ver ARQUITETURA, "Convenções de harness").
   Verificar: `bin/rails routes` lista só `session` (sem `passwords`); o teste da página inicial de F01 continua passando sem login.
2. **Completar a tabela `users`**: `name` e `role` (padrão `participant`, `NOT NULL`, `CHECK`), índice único em `email_address`.
   Verificar: `./bin/test test/models/user_test.rb` cobre padrão do papel e unicidade.
3. **Validações e normalização do `User`** (spec, decisão 4).
   Verificar: testes de modelo para nome vazio, e-mail mal formado, e-mail repetido com outra caixa e senha curta.
4. **Cadastro de participante**: rotas `registration`, controller, view e login automático após criar.
   Verificar: teste de integração cria conta, rejeita os casos inválidos com mensagem e ignora `role` enviado.
5. **Login e logout**: mensagem única de erro, redirecionamento por papel, botão "Sair", `rate_limit` de 100 por 3 minutos com mensagem em português.
   Verificar: teste de integração para sucesso, senha errada, e-mail inexistente, logout e 12 logins válidos seguidos sem bloqueio.
6. **Navegação no layout** conforme o estado de autenticação.
   Verificar: testes de integração conferem os links para visitante, participante e organizador.
7. **`Organizer::BaseController` e `GET /organizer`**.
   Verificar: teste de integração — visitante redirecionado ao login, participante 404, organizador 200.
8. **Seed das três contas**, idempotente.
   Verificar: teste que carrega a seed duas vezes e confere 3 usuários, papéis e autenticação com a senha documentada.
9. **`script/web.sh`** com `web_login`, `web_get`, `web_status` e `web_post` (token CSRF lido da meta tag `csrf-token` da página do formulário).
   Verificar: com a aplicação no ar, `web_login` com o organizador A seguido de `web_get /organizer` retorna 200.
10. **Gates e contrato**: `./bin/gates` verde; percorrer os itens do [contrato](contrato.md) com `./bin/up`, incluindo `./bin/down` e nova subida para o CX-01.
    Verificar: todos os itens passam.
