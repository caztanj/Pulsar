#scope_module

init_vm_atomics :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Atomics");
    if !object return;

    set_object_property(vm, object, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Atomics" });
}
