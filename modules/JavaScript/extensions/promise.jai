#scope_module

init_vm_promise :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Promise", promise_constructor, *vm.promise_prototype, length = 1.0);
    if !object return;

    prototype.kind = .PROMISE;

    add_instance_method(vm, prototype, "then",    promise_then,    length = 2.0);
    add_instance_method(vm, prototype, "catch",   promise_catch,   length = 1.0);
    add_instance_method(vm, prototype, "finally", promise_finally, length = 1.0);

    add_static_method(vm, object, "resolve", promise_static_resolve, length = 1.0);
    add_static_method(vm, object, "reject",  promise_static_reject,  length = 1.0);
    add_static_method(vm, object, "all",     promise_static_all,     length = 1.0);
    add_static_method(vm, object, "race",    promise_static_race,    length = 1.0);
}

allocate_promise :: (vm: *Vm, prototype: *Gc_Object = null) -> Value {
    object := allocate_object(vm);
    object.kind           = .PROMISE;
    object.promise_status = .PENDING;
    object.prototype      = ifx prototype then prototype else vm.promise_prototype;
    return .{ type = .OBJECT, object = object };
}

promise_reject_inner :: (vm: *Vm, promise_value: Value, reason: Value) {
    if promise_value.type != .OBJECT || !promise_value.object || promise_value.object.kind != .PROMISE return;
    promise_object := promise_value.object;

    if promise_object.promise_status != .PENDING return;

    promise_object.promise_status = .REJECTED;
    promise_object.promise_result = reason;

    write_barrier(vm, promise_object, reason);

    for promise_object.promise_then_callbacks {
        task := Microtask.{
            callback = it,
            argument = reason,
        };
        array_add(*vm.microtask_queue, task);
    }
    array_reset(*promise_object.promise_then_callbacks);
}

promise_resolve_inner :: (vm: *Vm, promise_value: Value, resolution: Value) {
    if promise_value.type != .OBJECT || !promise_value.object || promise_value.object.kind != .PROMISE return;

    if resolution.type == .OBJECT && resolution.object == promise_value.object {
        old_exception := vm.exception;
        old_has_exception := vm.has_exception;
        throw_exception(vm, "TypeError: Chaining cycle detected for promise");
        error_value := vm.exception;
        vm.exception = old_exception;
        vm.has_exception = old_has_exception;

        promise_reject_inner(vm, promise_value, error_value);
        return;
    }

    if resolution.type != .OBJECT && resolution.type != .ARRAY && resolution.type != .FUNCTION && resolution.type != .NATIVE_FUNCTION && resolution.type != .GENERATOR {
        promise_fulfill_inner(vm, promise_value, resolution);
        return;
    }

    resolution_object := ifx resolution.type == .GENERATOR resolution.generator_object else resolution.object;
    if !resolution_object {
        promise_fulfill_inner(vm, promise_value, resolution);
        return;
    }

    found_then, then_function := lookup_property(vm, resolution_object, "then");
    if vm.has_exception {
        exception_value := vm.exception;
        vm.has_exception = false;
        promise_reject_inner(vm, promise_value, exception_value);
        return;
    }

    if !found_then || (then_function.type != .FUNCTION && then_function.type != .NATIVE_FUNCTION && !(then_function.type == .OBJECT && then_function.object && then_function.object.kind == .PROXY)) {
        promise_fulfill_inner(vm, promise_value, resolution);
        return;
    }

    thenable_job_object := allocate_object(vm);
    thenable_job_object.is_not_constructor = true;
    set_object_property(vm, thenable_job_object, "__promise", promise_value);
    set_object_property(vm, thenable_job_object, "__thenable", resolution);
    set_object_property(vm, thenable_job_object, "__then_fn", then_function);

    job_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_resolve_thenable_job,
        object          = thenable_job_object,
    };

    task := Microtask.{
        callback = job_value,
        argument = .{},
    };
    array_add(*vm.microtask_queue, task);
}

promise_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Promise constructor cannot be invoked without 'new'");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION && !(arguments[0].type == .OBJECT && arguments[0].object && arguments[0].object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: Promise resolver undefined is not a function");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.promise_prototype, "Promise");
    if !ok return .{};

    promise_value := allocate_promise(vm, prototype);

    executor := arguments[0];
    resolve_function, reject_function := create_resolving_functions(vm, promise_value);

    call_value(vm, .{}, executor, .[ resolve_function, reject_function ]);
    if vm.has_exception {
        exception_value := vm.exception;
        vm.has_exception = false;
        call_value(vm, .{}, reject_function, .[ exception_value ]);
    }

    return promise_value;
}

promise_then :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .PROMISE {
        throw_exception(vm, "TypeError: Promise.prototype.then called on non-promise");
        return .{};
    }

    promise_object := this.object;

    result_promise := allocate_promise(vm);

    on_fulfilled := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    on_rejected  := ifx arguments.count > 1 arguments[1] else Value.{ type = .UNDEFINED };

    reaction_object := allocate_object(vm);
    reaction_object.is_not_constructor = true;
    array_add(*reaction_object.fields, result_promise);
    array_add(*reaction_object.fields, on_fulfilled);
    array_add(*reaction_object.fields, on_rejected);
    array_add(*reaction_object.fields, this);

    reaction_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_reaction_job,
        object          = reaction_object,
    };

    if promise_object.promise_status == .FULFILLED || promise_object.promise_status == .REJECTED {
        task := Microtask.{
            callback = reaction_value,
            argument = promise_object.promise_result,
        };
        array_add(*vm.microtask_queue, task);
    } else {
        array_add(*promise_object.promise_then_callbacks, reaction_value);
    }

    return result_promise;
}

#scope_file

create_resolving_functions :: (vm: *Vm, promise_value: Value) -> (resolve: Value, reject: Value) {
    already_resolved_object := allocate_object(vm);
    already_resolved_object.primitive_value = .{ type = .BOOLEAN, boolean = false };

    resolve_object := allocate_object(vm);
    resolve_object.is_not_constructor = true;
    resolve_object.prototype = vm.function_prototype;
    set_object_property(vm, resolve_object, "__promise", promise_value);
    set_object_property(vm, resolve_object, "__already_resolved", .{ type = .OBJECT, object = already_resolved_object });

    set_object_property(vm, resolve_object, "length", .{ type = .NUMBER, number = 1.0 });
    set_object_property(vm, resolve_object, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, resolve_object, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_object, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_object, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, resolve_object, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_object, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_object, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    resolve_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_resolve_function,
        object          = resolve_object,
    };

    reject_object := allocate_object(vm);
    reject_object.is_not_constructor = true;
    reject_object.prototype = vm.function_prototype;
    set_object_property(vm, reject_object, "__promise", promise_value);
    set_object_property(vm, reject_object, "__already_resolved", .{ type = .OBJECT, object = already_resolved_object });

    set_object_property(vm, reject_object, "length", .{ type = .NUMBER, number = 1.0 });
    set_object_property(vm, reject_object, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, reject_object, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_object, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_object, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, reject_object, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_object, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_object, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    reject_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_reject_function,
        object          = reject_object,
    };

    return resolve_value, reject_value;
}

promise_resolve_function :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object {
        found_promise, promise_value := lookup_property(vm, function_object, "__promise");
        found_already_resolved, already_resolved_value := lookup_property(vm, function_object, "__already_resolved");

        if found_already_resolved && already_resolved_value.type == .OBJECT && already_resolved_value.object {
            if already_resolved_value.object.primitive_value.boolean return .{};
            already_resolved_value.object.primitive_value.boolean = true;
        }

        if found_promise {
            resolution := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            promise_resolve_inner(vm, promise_value, resolution);
        }
    }
    return .{};
}

promise_reject_function :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object {
        found_promise, promise_value := lookup_property(vm, function_object, "__promise");
        found_already_resolved, already_resolved_value := lookup_property(vm, function_object, "__already_resolved");

        if found_already_resolved && already_resolved_value.type == .OBJECT && already_resolved_value.object {
            if already_resolved_value.object.primitive_value.boolean return .{};
            already_resolved_value.object.primitive_value.boolean = true;
        }

        if found_promise {
            reason := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            promise_reject_inner(vm, promise_value, reason);
        }
    }
    return .{};
}

promise_fulfill_inner :: (vm: *Vm, promise_value: Value, value: Value) {
    if promise_value.type != .OBJECT || !promise_value.object || promise_value.object.kind != .PROMISE return;
    promise_object := promise_value.object;

    if promise_object.promise_status != .PENDING return;

    promise_object.promise_status = .FULFILLED;
    promise_object.promise_result = value;

    write_barrier(vm, promise_object, value);

    for promise_object.promise_then_callbacks {
        task := Microtask.{
            callback = it,
            argument = value,
        };
        array_add(*vm.microtask_queue, task);
    }
    array_reset(*promise_object.promise_then_callbacks);
}

promise_resolve_thenable_job :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object {
        _, promise_value := lookup_property(vm, function_object, "__promise");
        _, thenable      := lookup_property(vm, function_object, "__thenable");
        _, then_function := lookup_property(vm, function_object, "__then_fn");

        resolve_function, reject_function := create_resolving_functions(vm, promise_value);

        call_value(vm, thenable, then_function, .[ resolve_function, reject_function ]);
        if vm.has_exception {
            exception_value := vm.exception;
            vm.has_exception = false;
            call_value(vm, .{}, reject_function, .[ exception_value ]);
        }
    }
    return .{};
}

promise_reaction_job :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object && function_object.fields.count >= 4 {
        result_promise := function_object.fields[0];
        on_fulfilled   := function_object.fields[1];
        on_rejected    := function_object.fields[2];
        parent_promise := function_object.fields[3];

        argument_value := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

        is_rejected := false;
        if parent_promise.type == .OBJECT && parent_promise.object && parent_promise.object.kind == .PROMISE {
            is_rejected = (parent_promise.object.promise_status == .REJECTED);
        }

        handler := ifx is_rejected on_rejected else on_fulfilled;

        if handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION || (handler.type == .OBJECT && handler.object && handler.object.kind == .PROXY) {
            result_value := call_value(vm, .{}, handler, .[argument_value]);
            if vm.has_exception {
                exception_value := vm.exception;
                vm.has_exception = false;
                promise_reject_inner(vm, result_promise, exception_value);
            } else {
                promise_resolve_inner(vm, result_promise, result_value);
            }
        } else {
            if is_rejected {
                promise_reject_inner(vm, result_promise, argument_value);
            } else {
                promise_resolve_inner(vm, result_promise, argument_value);
            }
        }
    }
    return .{};
}

promise_catch :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    on_rejected := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    return promise_then(vm, this, .[ .{ type = .UNDEFINED }, on_rejected ], false);
}

promise_finally :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .PROMISE {
        throw_exception(vm, "TypeError: Promise.prototype.finally called on non-promise");
        return .{};
    }
    on_finally := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    return promise_then(vm, this, .[ on_finally, on_finally ], false);
}

get_capabilities_executor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object {
        found_capability, capability_value := lookup_property(vm, function_object, "__capability");
        if found_capability && capability_value.type == .OBJECT && capability_value.object {
            capability_object := capability_value.object;

            resolve_argument := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            reject_argument  := ifx arguments.count > 1 arguments[1] else Value.{ type = .UNDEFINED };

            found_resolve, resolve_value := lookup_property(vm, capability_object, "__resolve");
            found_reject, reject_value   := lookup_property(vm, capability_object, "__reject");

            if found_resolve && resolve_value.type != .UNDEFINED {
                throw_exception(vm, "TypeError: Promise resolve function already set");
                return .{};
            }
            if found_reject && reject_value.type != .UNDEFINED {
                throw_exception(vm, "TypeError: Promise reject function already set");
                return .{};
            }

            set_object_property(vm, capability_object, "__resolve", resolve_argument);
            set_object_property(vm, capability_object, "__reject", reject_argument);
        }
    }
    return .{};
}

create_promise_capability_record :: (vm: *Vm, constructor_value: Value) -> (success: bool, capability: Promise_Capability) {
    if !is_constructor(vm, constructor_value) {
        throw_exception(vm, "TypeError: Promise constructor is not a constructor");
        return false, .{};
    }

    capability_object := allocate_object(vm);
    set_object_property(vm, capability_object, "__resolve", .{ type = .UNDEFINED });
    set_object_property(vm, capability_object, "__reject", .{ type = .UNDEFINED });

    executor_object := allocate_object(vm);
    executor_object.is_not_constructor = true;
    executor_object.prototype = vm.function_prototype;
    set_object_property(vm, executor_object, "__capability", .{ type = .OBJECT, object = capability_object });

    set_object_property(vm, executor_object, "length", .{ type = .NUMBER, number = 2.0 });
    set_object_property(vm, executor_object, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, executor_object, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_object, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_object, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, executor_object, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_object, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_object, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    executor_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = get_capabilities_executor,
        object          = executor_object,
    };

    promise_value := call_value(vm, .{}, constructor_value, .[ executor_value ], is_new = true);
    if vm.has_exception return false, .{};

    found_resolve, resolve_function := lookup_property(vm, capability_object, "__resolve");
    found_reject, reject_function   := lookup_property(vm, capability_object, "__reject");

    if !found_resolve || (resolve_function.type != .FUNCTION && resolve_function.type != .NATIVE_FUNCTION && !(resolve_function.type == .OBJECT && resolve_function.object && resolve_function.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: Promise capability resolve is not a function");
        return false, .{};
    }

    if !found_reject || (reject_function.type != .FUNCTION && reject_function.type != .NATIVE_FUNCTION && !(reject_function.type == .OBJECT && reject_function.object && reject_function.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: Promise capability reject is not a function");
        return false, .{};
    }

    capability: Promise_Capability;
    capability.promise = promise_value;
    capability.resolve = resolve_function;
    capability.reject  = reject_function;

    return true, capability;
}

promise_static_resolve :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Promise.resolve called on non-object");
        return .{};
    }

    resolution_value := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

    if resolution_value.type == .OBJECT && resolution_value.object && resolution_value.object.kind == .PROMISE {
        found, constructor_value := lookup_property(vm, resolution_value.object, "constructor");
        if found && values_strict_equal(constructor_value, this) {
            return resolution_value;
        }
    }

    if this.object == vm.current_native_callee.object {
        promise_value := allocate_promise(vm);
        promise_resolve_inner(vm, promise_value, resolution_value);
        return promise_value;
    }

    success, capability := create_promise_capability_record(vm, this);
    if !success return .{};

    call_value(vm, .{}, capability.resolve, .[ resolution_value ]);
    if vm.has_exception return .{};

    return capability.promise;
}

promise_static_reject :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Promise.reject called on non-object");
        return .{};
    }

    reason_value := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

    if this.object == vm.current_native_callee.object {
        promise_value := allocate_promise(vm);
        promise_reject_inner(vm, promise_value, reason_value);
        return promise_value;
    }

    success, capability := create_promise_capability_record(vm, this);
    if !success return .{};

    call_value(vm, .{}, capability.reject, .[ reason_value ]);
    if vm.has_exception return .{};

    return capability.promise;
}

promise_static_all :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result_promise := allocate_promise(vm);

    array_value := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    if array_value.type != .ARRAY && (array_value.type != .OBJECT || !array_value.object) {
        promise_resolve_inner(vm, result_promise, .{ type = .ARRAY, object = allocate_object(vm) });
        return result_promise;
    }

    elements: [..] Value;
    elements.allocator = temp;
    if array_value.object {
        for array_value.object.elements {
            if it.type != .EMPTY array_add(*elements, it);
        }
    }

    if elements.count == 0 {
        promise_resolve_inner(vm, result_promise, .{ type = .ARRAY, object = allocate_object(vm) });
        return result_promise;
    }

    promise_resolve_inner(vm, result_promise, array_value);
    return result_promise;
}

promise_static_race :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result_promise := allocate_promise(vm);
    return result_promise;
}

Promise_Capability :: struct {
    promise: Value;
    resolve: Value;
    reject:  Value;
}
