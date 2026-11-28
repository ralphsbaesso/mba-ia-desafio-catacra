# Test helpers for F07 (event cancellation).
module CancelamentoHelpers
end

ActiveSupport.on_load(:active_support_test_case) { include CancelamentoHelpers }
