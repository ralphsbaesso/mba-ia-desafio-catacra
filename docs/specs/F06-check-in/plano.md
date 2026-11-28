# F06 — Check-in: plano

Feature da wave paralela: branch `feature/F06-check-in`, em worktree próprio, integrada por PR. Detalhes em [spec.md](spec.md).

1. **Operação `Tickets::CheckIn`.** Normalização do código, ordem de avaliação, `UPDATE` condicional e constante `MESSAGES`.
   *Verificar:* teste de operação com um caso por linha da tabela de R10, mais os casos de precedência (evento cancelado + código inexistente → `:invalid`; evento cancelado + ingresso já utilizado → `:event_cancelled`; não confirmado em evento ativo → `:not_confirmed`) e o código de outro evento.

2. **Atomicidade.** `check_in_concurrency_test.rb` com 10 threads no mesmo código.
   *Verificar:* 1 `:granted` e 9 `:already_used`; o teste passa 10 vezes seguidas.

3. **Controller.** `Organizer::CheckInsController#create` para a rota já declarada, lendo `check_in[code]`, com redirect e flash.
   *Verificar:* teste de integração: dono recebe a mensagem; outro organizador recebe 404 e o ingresso não é marcado; participante recebe 404; visitante é levado ao login.

4. **Formulário na página de gestão.** Preencher `organizer/events/_check_in.html.erb`; exibir em evento publicado e cancelado.
   *Verificar:* teste de integração: a página de gestão do evento publicado contém o formulário; após o POST, a página mostra a mensagem exata dentro de `#check-in-result` (`assert_select "#check-in-result", text: ...`); rascunho não mostra o formulário.

5. **Gates e contrato.** `./bin/gates` verde; percorrer [contrato.md](contrato.md) com o produto no ar; abrir o PR.
