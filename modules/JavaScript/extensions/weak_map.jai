#scope_module

init_vm_weak_map :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "WeakMap", weak_map_constructor, *vm.weak_map_prototype, length = 0.0);
    if !object return;

    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "WeakMap" });

    add_instance_method(vm, prototype, "delete", weak_map_delete, length = 1.0);
    add_instance_method(vm, prototype, "get",    weak_map_get,    length = 1.0);
    add_instance_method(vm, prototype, "has",    weak_map_has,    length = 1.0);
    add_instance_method(vm, prototype, "set",    weak_map_set,    length = 2.0);
}

iterator_close :: (vm: *Vm, iterator: Value) {
    if iterator.type != .OBJECT || !iterator.object return;

    found_return, return_method := lookup_property(vm, iterator.object, "return");
    if !found_return || (return_method.type != .FUNCTION && return_method.type != .NATIVE_FUNCTION) return;

    if vm.has_exception {
        saved_exception       := vm.exception;
        saved_stack_trace     := vm.stack_trace;
        saved_has_stack_trace := vm.has_stack_trace;

        vm.has_exception = false;
        vm.exception = .{};
        vm.stack_trace = "";
        vm.has_stack_trace = false;

        call_value(vm, iterator, return_method, .[]);

        vm.has_exception   = true;
        vm.exception       = saved_exception;
        vm.stack_trace     = saved_stack_trace;
        vm.has_stack_trace = saved_has_stack_trace;
    } else {
        call_value(vm, iterator, return_method, .[]);
    }
}

#scope_file

weak_map_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor WeakMap requires 'new'");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.weak_map_prototype, "WeakMap");
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .WEAK_MAP;
    object.prototype = prototype;

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        iterable := arguments[0];
        found_adder, adder := lookup_property(vm, object, "set");
        if vm.has_exception return .{};
        if !found_adder || (adder.type != .FUNCTION && adder.type != .NATIVE_FUNCTION) {
            throw_exception(vm, "TypeError: WeakMap.prototype.set is not callable");
            return .{};
        }

        iterator_object: *Gc_Object;
        if iterable.type == .OBJECT || iterable.type == .ARRAY || iterable.type == .FUNCTION || iterable.type == .NATIVE_FUNCTION || iterable.type == .SYMBOL {
            iterator_object = iterable.object;
        } else if iterable.type == .GENERATOR {
            iterator_object = iterable.generator_object;
        } else if iterable.type == .STRING {
            iterator_object = vm.string_prototype;
        } else if iterable.type == .NUMBER {
            iterator_object = vm.number_prototype;
        } else if iterable.type == .BOOLEAN {
            iterator_object = vm.boolean_prototype;
        } else {
            throw_exception(vm, "TypeError: iterable is not an object");
            return .{};
        }

        found_method, method := lookup_property(vm, iterator_object, "@@Symbol.iterator");
        if vm.has_exception return .{};

        if !found_method || method.type == .UNDEFINED || method.type == .NULL {
            if iterable.type == .ARRAY && iterator_object && iterator_object.kind == .ARRAY {
                for iterator_object.elements {
                    if it.type != .OBJECT && it.type != .ARRAY {
                        throw_exception(vm, "TypeError: Iterator value is not an entry object");
                        return .{};
                    }
                    found_0, entry_key := lookup_property(vm, it.object, "0");
                    if vm.has_exception return .{};
                    if !found_0 entry_key = .{ type = .UNDEFINED };

                    found_1, entry_value := lookup_property(vm, it.object, "1");
                    if vm.has_exception return .{};
                    if !found_1 entry_value = .{ type = .UNDEFINED };

                    call_value(vm, Value.{ type = .OBJECT, object = object }, adder, .[entry_key, entry_value]);
                    if vm.has_exception return .{};
                }
                return .{ type = .OBJECT, object = object };
            }

            throw_exception(vm, "TypeError: object is not iterable");
            return .{};
        }

        if method.type != .FUNCTION && method.type != .NATIVE_FUNCTION {
            throw_exception(vm, "TypeError: Symbol.iterator is not callable");
            return .{};
        }

        iterator := call_value(vm, iterable, method, .[]);
        if vm.has_exception return .{};

        if iterator.type != .OBJECT || !iterator.object {
            throw_exception(vm, "TypeError: iterator is not an object");
            return .{};
        }

        while true {
            found_next, next_method := lookup_property(vm, iterator.object, "next");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }

            if !found_next || (next_method.type != .FUNCTION && next_method.type != .NATIVE_FUNCTION) {
                throw_exception(vm, "TypeError: iterator next is not callable");
                iterator_close(vm, iterator);
                return .{};
            }

            next_result := call_value(vm, iterator, next_method, .[]);
            if vm.has_exception {
                return .{};
            }

            if next_result.type != .OBJECT || !next_result.object {
                throw_exception(vm, "TypeError: iterator next() returned a non-object");
                iterator_close(vm, iterator);
                return .{};
            }

            found_done, done_value := lookup_property(vm, next_result.object, "done");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }

            if found_done && is_truthy(done_value) break;

            found_value, value := lookup_property(vm, next_result.object, "value");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }

            if (value.type != .OBJECT && value.type != .ARRAY) || !value.object {
                throw_exception(vm, "TypeError: Iterator value is not an entry object");
                iterator_close(vm, iterator);
                return .{};
            }

            found_entry_key, key := lookup_property(vm, value.object, "0");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }
            if !found_entry_key key = .{ type = .UNDEFINED };

            found_entry_value, entry_value := lookup_property(vm, value.object, "1");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }
            if !found_entry_value entry_value = .{ type = .UNDEFINED };

            call_value(vm, Value.{ type = .OBJECT, object = object }, adder, .[key, entry_value]);
            if vm.has_exception {
                iterator_close(vm, iterator);
                return .{};
            }
        }
    }

    return .{ type = .OBJECT, object = object };
}

weak_map_set :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_MAP {
        throw_exception(vm, "TypeError: WeakMap.prototype.set called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        throw_exception(vm, "TypeError: Invalid value used as weak map key");
        return .{};
    }

    key   := arguments[0];
    value := ifx arguments.count > 1 then arguments[1] else Value.{ type = .UNDEFINED };

    object := this.object;

    if object.map_entries.count > 0 {
        for 0..object.map_entries.count / 2 - 1 {
            if values_strict_equal(object.map_entries[it * 2], key) {
                object.map_entries[it * 2 + 1] = value;
                return this;
            }
        }
    }

    array_add(*object.map_entries, key);
    array_add(*object.map_entries, value);

    return this;
}

weak_map_get :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_MAP {
        throw_exception(vm, "TypeError: WeakMap.prototype.get called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        return .{ type = .UNDEFINED };
    }

    key := arguments[0];
    object := this.object;

    if object.map_entries.count > 0 {
        for 0..object.map_entries.count / 2 - 1 {
            if values_strict_equal(object.map_entries[it * 2], key) {
                return object.map_entries[it * 2 + 1];
            }
        }
    }

    return .{ type = .UNDEFINED };
}

weak_map_has :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_MAP {
        throw_exception(vm, "TypeError: WeakMap.prototype.has called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        return .{ type = .BOOLEAN, boolean = false };
    }

    key := arguments[0];
    object := this.object;

    if object.map_entries.count > 0 {
        for 0..object.map_entries.count / 2 - 1 {
            if values_strict_equal(object.map_entries[it * 2], key) {
                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

weak_map_delete :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_MAP {
        throw_exception(vm, "TypeError: WeakMap.prototype.delete called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        return .{ type = .BOOLEAN, boolean = false };
    }

    key := arguments[0];
    object := this.object;

    if object.map_entries.count > 0 {
        for 0..object.map_entries.count / 2 - 1 {
            if values_strict_equal(object.map_entries[it * 2], key) {
                array_ordered_remove_by_index(*object.map_entries, it * 2 + 1);
                array_ordered_remove_by_index(*object.map_entries, it * 2);

                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}
