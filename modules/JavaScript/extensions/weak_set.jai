#scope_module

init_vm_weak_set :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "WeakSet", weak_set_constructor, *vm.weak_set_prototype, length = 0.0);
    if !object return;

    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "WeakSet" });

    add_instance_method(vm, prototype, "delete", weak_set_delete, length = 1.0);
    add_instance_method(vm, prototype, "has",    weak_set_has,    length = 1.0);
    add_instance_method(vm, prototype, "add",    weak_set_add,    length = 1.0);
}

#scope_file

weak_set_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor WeakSet requires 'new'");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.weak_set_prototype, "WeakSet");
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .WEAK_SET;
    object.prototype = prototype;

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        iterable := arguments[0];
        found_adder, adder := lookup_property(vm, object, "add");
        if vm.has_exception return .{};
        if !found_adder || (adder.type != .FUNCTION && adder.type != .NATIVE_FUNCTION) {
            throw_exception(vm, "TypeError: WeakSet.prototype.add is not callable");
            return .{};
        }

        if iterable.type == .ARRAY && iterable.object && iterable.object.kind == .ARRAY {
            for iterable.object.elements {
                call_value(vm, Value.{ type = .OBJECT, object = object }, adder, .[it]);
                if vm.has_exception return .{};
            }
            return .{ type = .OBJECT, object = object };
        }

        if iterable.type == .OBJECT || iterable.type == .ARRAY {
            found_iterator, iterator_function := lookup_property(vm, iterable.object, "@@Symbol.iterator");
            if vm.has_exception return .{};
            if found_iterator && (iterator_function.type == .FUNCTION || iterator_function.type == .NATIVE_FUNCTION) {
                iterator := call_value(vm, iterable, iterator_function, .[]);
                if vm.has_exception return .{};
                if iterator.type != .OBJECT && iterator.type != .ARRAY return .{};

                found_next, next_function := lookup_property(vm, iterator.object, "next");
                if vm.has_exception return .{};
                if !found_next || (next_function.type != .FUNCTION && next_function.type != .NATIVE_FUNCTION) {
                    throw_exception(vm, "TypeError: Iterator next is not callable");
                    return .{};
                }

                while true {
                    next_result := call_value(vm, iterator, next_function, .[]);
                    if vm.has_exception return .{};
                    if next_result.type != .OBJECT && next_result.type != .ARRAY {
                        throw_exception(vm, "TypeError: Iterator result is not an object");
                        return .{};
                    }

                    found_done, done_value := lookup_property(vm, next_result.object, "done");
                    if vm.has_exception return .{};
                    if found_done && is_truthy(done_value) break;

                    found_value, item_value := lookup_property(vm, next_result.object, "value");
                    if vm.has_exception return .{};
                    if found_value {
                        call_value(vm, Value.{ type = .OBJECT, object = object }, adder, .[item_value]);
                        if vm.has_exception {
                            iterator_close(vm, iterator);
                            return .{};
                        }
                    }
                }
                return .{ type = .OBJECT, object = object };
            }
        }
    }

    return .{ type = .OBJECT, object = object };
}

weak_set_add :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_SET {
        throw_exception(vm, "TypeError: WeakSet.prototype.add called on incompatible receiver");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .OBJECT && arguments[0].type != .ARRAY && arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION && arguments[0].type != .SYMBOL) {
        throw_exception(vm, "TypeError: Invalid value used in weak set");
        return .{};
    }

    target := arguments[0].object;
    if !target {
        throw_exception(vm, "TypeError: Invalid value used in weak set");
        return .{};
    }

    for this.object.map_entries {
        if it.type == .OBJECT && it.object == target return this;
    }

    array_add(*this.object.map_entries, arguments[0]);
    return this;
}

weak_set_has :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_SET {
        throw_exception(vm, "TypeError: WeakSet.prototype.has called on incompatible receiver");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .OBJECT && arguments[0].type != .ARRAY && arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION && arguments[0].type != .SYMBOL) {
        return .{ type = .BOOLEAN, boolean = false };
    }

    target := arguments[0].object;
    if !target return .{ type = .BOOLEAN, boolean = false };

    for this.object.map_entries {
        if it.type == .OBJECT && it.object == target return .{ type = .BOOLEAN, boolean = true };
    }

    return .{ type = .BOOLEAN, boolean = false };
}

weak_set_delete :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_SET {
        throw_exception(vm, "TypeError: WeakSet.prototype.delete called on incompatible receiver");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .OBJECT && arguments[0].type != .ARRAY && arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION && arguments[0].type != .SYMBOL) {
        return .{ type = .BOOLEAN, boolean = false };
    }

    target := arguments[0].object;
    if !target return .{ type = .BOOLEAN, boolean = false };

    for this.object.map_entries {
        if it.type == .OBJECT && it.object == target {
            array_ordered_remove_by_index(*this.object.map_entries, it_index);
            return .{ type = .BOOLEAN, boolean = true };
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}
