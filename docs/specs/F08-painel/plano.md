# F08 — Painel do evento · Plano

Branch `feature/F08-painel`, em worktree próprio. Só depende de F01–F04. Spec: [spec.md](spec.md).

1. **Testes da consulta (vermelho).** Escrever `test/services/events/dashboard_test.rb` com um evento que tenha ingressos em todos os status, preços diferentes e check-ins: confere os seis métodos; evento vazio; evento cancelado com vagas 0; ingresso `refunded` com check-in fora de Check-ins; ingressos de outro evento ignorados.
   Verificar: os testes falham por falta de `Events::Dashboard`.
2. **`Events::Dashboard`.** Implementar com uma consulta agregada (`COUNT(*) FILTER`, `SUM ... FILTER`) e `seats_available` delegado ao evento.
   Verificar: testes da etapa 1 passam; o log de teste mostra uma única consulta em `tickets` para contagens e soma.
3. **Receita com preço vigente.** Teste que usa `Tickets::Purchase` de verdade: compra, muda `price_cents` do evento, compra de novo, executa os jobs do gateway; a receita é a soma dos dois preços.
   Verificar: teste passa.
4. **Partial do painel.** Preencher `_dashboard.html.erb` com os seis rótulos exatos, atributos `data-dashboard` e Receita formatada por `format_brl`.
   Verificar: teste de integração da página de gestão encontra cada rótulo e valor (`assert_select "[data-dashboard=revenue]", text: "R$ 250,00"`).
5. **Integração com compras reais.** Teste de integração: uma compra confirmada, uma pendente e uma recusada via `Tickets::Purchase` e jobs; a página mostra Confirmados 1, Pendentes 1, vagas igual à lotação menos 2.
   Verificar: teste passa.
6. **Lotação editada.** Teste de integração: organizador aumenta a lotação pelo `PATCH` do evento; Vagas disponíveis acompanha.
   Verificar: teste passa.
7. **Acesso.** Teste de integração: outro organizador e participante recebem 404 sem nenhum `data-dashboard` na resposta; visitante vai para o login.
   Verificar: teste passa.
8. **Gates e contrato.** Rodar `./bin/gates` e percorrer o [contrato](contrato.md) com o app no ar.
   Verificar: gates com código 0 e todos os itens do contrato atendidos.
