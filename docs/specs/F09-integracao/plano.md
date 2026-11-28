# F09 — Integração e fluxo do avaliador · Plano

Na `main`, depois de F05, F06, F07 e F08 mergeadas. Spec: [spec.md](spec.md).

1. **Conferir a main integrada.** Com os quatro PRs mergeados, rodar `./bin/gates` e `./bin/up`.
   Verificar: gates com código 0; a página de gestão mostra painel, check-in e cancelamento juntos.
2. **Ajudantes do teste de fluxo.** Login por perfil, criar e publicar evento pela interface, comprar pela API, consultar ingresso, ler o painel por `data-dashboard`, ler o resultado do check-in em `#check-in-result`, executar o job do gateway de um ingresso (o único acesso direto ao domínio permitido no teste; todo o resto é HTTP).
   Verificar: um teste mínimo (criar, publicar, listar na API) passa.
3. **Passos 2 a 8.** Rascunho fora da vitrine e da API, data passada rejeitada, publicação, conta nova comprando na vitrine, compra pela API com cartão lento, `sold_out` na API e **Ingressos esgotados** na vitrine, recusa liberando vaga.
   Verificar: `bin/rails test test/integration/evaluator_flow_test.rb` passa.
4. **Passos 9 a 11.** Lotação e preço editados, painel com Receita R$ 350,00, quatro mensagens de check-in, Check-ins 1, isolamento do organizador B, do participante e do visitante, código de E2 inválido em E1.
   Verificar: mesmo comando.
5. **Passos 12 a 14.** Compra lenta e rápida em E3, cancelamento antes da resposta lenta, API com `404 event_not_available`, `refunded` e `cancelled`, job tardio sem efeito, check-in com **Evento cancelado** dentro de `#check-in-result`, painel com Estornados 1.
   Verificar: mesmo comando. Esta etapa cobre CX-13, CX-14 e CX-15.
6. **Passos 15 e 16.** 30 compras em evento de lotação 5 (5 × `202`, 25 × `409`), painel Confirmados 5; `401` nas três rotas, `422` e `404 ticket_not_found`.
   Verificar: mesmo comando; depois `./bin/gates` completo.
7. **`bin/burst`.** O script já existe (F05); ajustar para ficar conforme a spec (padrão de 5 rodadas, mensagem clara com o app fora do ar).
   Verificar: com o app no ar, `./bin/burst` termina com código 0 e cinco rodadas de 5 × `202` e 25 × `409`; com o app fora do ar, termina com código 1; depois da rajada, o log do `web` não contém número de cartão.
8. **Corrigir regressões.** Para cada falha das etapas 3 a 7: teste que reproduz, correção, gates.
   Verificar: `./bin/gates` com código 0.
9. **README, AGENTS.md e índice.** Escrever o README final com os links dos PRs da W5; citar `bin/burst` no `AGENTS.md`; atualizar `docs/INDEX.md`.
   Verificar: todos os links relativos apontam para arquivos existentes; os endereços, credenciais e chave do README são os que o app usa.
10. **Execução em clone limpo.** Derrubar o ambiente, clonar a `main` em pasta vazia, `./bin/up` e passos 1 a 17 com tempos reais, pelo avaliador independente.
    Verificar: relatório novo em `relatorios/` aprovando todos os itens do [contrato](contrato.md).
11. **Estado final.** Atualizar `docs/state.json`: nove features concluídas, cada uma com o relatório mais recente.
    Verificar: todos os caminhos do arquivo existem (item I-F09-11 do contrato).
