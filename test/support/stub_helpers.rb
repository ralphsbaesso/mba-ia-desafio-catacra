# Minitest 6 no longer ships Object#stub. Replaces a singleton method of
# +object+ while the block runs and restores it afterwards.
module StubHelpers
  def with_stubbed(object, method_name, implementation)
    singleton = object.singleton_class
    original = singleton.instance_method(method_name) if singleton.method_defined?(method_name, false)
    singleton.define_method(method_name, &implementation)
    yield
  ensure
    if original
      singleton.define_method(method_name, original)
    else
      singleton.remove_method(method_name)
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) { include StubHelpers }
