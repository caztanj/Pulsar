#scope_module

init_vm_global_this :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "globalThis");
    if !object return;

    object.kind = .GLOBAL_PROXY;
}
