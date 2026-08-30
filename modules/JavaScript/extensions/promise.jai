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

allocate_promise :: (vm: *Vm, proto: *Gc_Object = null) -> Value {
    object := allocate_object(vm);
    object.kind           = .PROMISE;
    object.promise_status = .PENDING;
    object.prototype      = ifx proto then proto else vm.promise_prototype;
    return .{ type = .OBJECT, object = object };
}

create_resolving_functions :: (vm: *Vm, promise_val: Value) -> (resolve: Value, reject: Value) {
    already_resolved_obj := allocate_object(vm);
    already_resolved_obj.primitive_value = .{ type = .BOOLEAN, boolean = false };

    resolve_obj := allocate_object(vm);
    resolve_obj.is_not_constructor = true;
    resolve_obj.prototype = vm.function_prototype;
    set_object_property(vm, resolve_obj, "__promise", promise_val);
    set_object_property(vm, resolve_obj, "__already_resolved", .{ type = .OBJECT, object = already_resolved_obj });

    set_object_property(vm, resolve_obj, "length", .{ type = .NUMBER, number = 1.0 });
    set_object_property(vm, resolve_obj, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, resolve_obj, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_obj, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_obj, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, resolve_obj, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_obj, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, resolve_obj, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    resolve_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_resolve_fn,
        object          = resolve_obj,
    };

    reject_obj := allocate_object(vm);
    reject_obj.is_not_constructor = true;
    reject_obj.prototype = vm.function_prototype;
    set_object_property(vm, reject_obj, "__promise", promise_val);
    set_object_property(vm, reject_obj, "__already_resolved", .{ type = .OBJECT, object = already_resolved_obj });

    set_object_property(vm, reject_obj, "length", .{ type = .NUMBER, number = 1.0 });
    set_object_property(vm, reject_obj, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, reject_obj, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_obj, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_obj, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, reject_obj, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_obj, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, reject_obj, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    reject_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_reject_fn,
        object          = reject_obj,
    };

    return resolve_val, reject_val;
}

promise_resolve_fn :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    fn_obj := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if fn_obj {
        found_p, promise_val := lookup_property(vm, fn_obj, "__promise");
        found_ar, ar_val := lookup_property(vm, fn_obj, "__already_resolved");

        if found_ar && ar_val.type == .OBJECT && ar_val.object {
            if ar_val.object.primitive_value.boolean return .{};
            ar_val.object.primitive_value.boolean = true;
        }

        if found_p {
            resolution := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            promise_resolve_inner(vm, promise_val, resolution);
        }
    }
    return .{};
}

promise_reject_fn :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    fn_obj := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if fn_obj {
        found_p, promise_val := lookup_property(vm, fn_obj, "__promise");
        found_ar, ar_val := lookup_property(vm, fn_obj, "__already_resolved");

        if found_ar && ar_val.type == .OBJECT && ar_val.object {
            if ar_val.object.primitive_value.boolean return .{};
            ar_val.object.primitive_value.boolean = true;
        }

        if found_p {
            reason := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            promise_reject_inner(vm, promise_val, reason);
        }
    }
    return .{};
}

promise_fulfill_inner :: (vm: *Vm, promise_val: Value, value: Value) {
    if promise_val.type != .OBJECT || !promise_val.object || promise_val.object.kind != .PROMISE return;
    promise_object := promise_val.object;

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

promise_reject_inner :: (vm: *Vm, promise_val: Value, reason: Value) {
    if promise_val.type != .OBJECT || !promise_val.object || promise_val.object.kind != .PROMISE return;
    promise_object := promise_val.object;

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

promise_resolve_thenable_job :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    fn_obj := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if fn_obj {
        _, promise_val := lookup_property(vm, fn_obj, "__promise");
        _, thenable    := lookup_property(vm, fn_obj, "__thenable");
        _, then_fn     := lookup_property(vm, fn_obj, "__then_fn");

        resolve_fn, reject_fn := create_resolving_functions(vm, promise_val);

        call_value(vm, thenable, then_fn, .[ resolve_fn, reject_fn ]);
        if vm.has_exception {
            exc := vm.exception;
            vm.has_exception = false;
            call_value(vm, .{}, reject_fn, .[ exc ]);
        }
    }
    return .{};
}

promise_resolve_inner :: (vm: *Vm, promise_val: Value, resolution: Value) {
    if promise_val.type != .OBJECT || !promise_val.object || promise_val.object.kind != .PROMISE return;

    if resolution.type == .OBJECT && resolution.object == promise_val.object {
        old_exc := vm.exception;
        old_has := vm.has_exception;
        throw_exception(vm, "TypeError: Chaining cycle detected for promise");
        err := vm.exception;
        vm.exception = old_exc;
        vm.has_exception = old_has;

        promise_reject_inner(vm, promise_val, err);
        return;
    }

    if resolution.type != .OBJECT && resolution.type != .ARRAY && resolution.type != .FUNCTION && resolution.type != .NATIVE_FUNCTION && resolution.type != .GENERATOR {
        promise_fulfill_inner(vm, promise_val, resolution);
        return;
    }

    res_obj := ifx resolution.type == .GENERATOR resolution.generator_object else resolution.object;
    if !res_obj {
        promise_fulfill_inner(vm, promise_val, resolution);
        return;
    }

    found_then, then_fn := lookup_property(vm, res_obj, "then");
    if vm.has_exception {
        exc := vm.exception;
        vm.has_exception = false;
        promise_reject_inner(vm, promise_val, exc);
        return;
    }

    if !found_then || (then_fn.type != .FUNCTION && then_fn.type != .NATIVE_FUNCTION && !(then_fn.type == .OBJECT && then_fn.object && then_fn.object.kind == .PROXY)) {
        promise_fulfill_inner(vm, promise_val, resolution);
        return;
    }

    thenable_job_obj := allocate_object(vm);
    thenable_job_obj.is_not_constructor = true;
    set_object_property(vm, thenable_job_obj, "__promise", promise_val);
    set_object_property(vm, thenable_job_obj, "__thenable", resolution);
    set_object_property(vm, thenable_job_obj, "__then_fn", then_fn);

    job_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_resolve_thenable_job,
        object          = thenable_job_obj,
    };

    task := Microtask.{
        callback = job_val,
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

    ok, proto := get_prototype_from_constructor(vm, this, vm.promise_prototype, "Promise");
    if !ok return .{};

    promise_val := allocate_promise(vm, proto);

    executor := arguments[0];
    resolve_fn, reject_fn := create_resolving_functions(vm, promise_val);

    call_value(vm, .{}, executor, .[ resolve_fn, reject_fn ]);
    if vm.has_exception {
        exc := vm.exception;
        vm.has_exception = false;
        call_value(vm, .{}, reject_fn, .[ exc ]);
    }

    return promise_val;
}

promise_reaction_job :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object && function_object.fields.count >= 4 {
        result_promise := function_object.fields[0];
        on_fulfilled   := function_object.fields[1];
        on_rejected    := function_object.fields[2];
        parent_promise := function_object.fields[3];

        arg := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

        is_rejected := false;
        if parent_promise.type == .OBJECT && parent_promise.object && parent_promise.object.kind == .PROMISE {
            is_rejected = (parent_promise.object.promise_status == .REJECTED);
        }

        handler := ifx is_rejected on_rejected else on_fulfilled;

        if handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION || (handler.type == .OBJECT && handler.object && handler.object.kind == .PROXY) {
            res := call_value(vm, .{}, handler, .[arg]);
            if vm.has_exception {
                exc := vm.exception;
                vm.has_exception = false;
                promise_reject_inner(vm, result_promise, exc);
            } else {
                promise_resolve_inner(vm, result_promise, res);
            }
        } else {
            if is_rejected {
                promise_reject_inner(vm, result_promise, arg);
            } else {
                promise_resolve_inner(vm, result_promise, arg);
            }
        }
    }
    return .{};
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

    reaction_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = promise_reaction_job,
        object          = reaction_object,
    };

    if promise_object.promise_status == .FULFILLED || promise_object.promise_status == .REJECTED {
        task := Microtask.{
            callback = reaction_val,
            argument = promise_object.promise_result,
        };
        array_add(*vm.microtask_queue, task);
    } else {
        array_add(*promise_object.promise_then_callbacks, reaction_val);
    }

    return result_promise;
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

Promise_Capability :: struct {
    promise: Value;
    resolve: Value;
    reject:  Value;
}

get_capabilities_executor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    fn_obj := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if fn_obj {
        found_cap, cap_val := lookup_property(vm, fn_obj, "__capability");
        if found_cap && cap_val.type == .OBJECT && cap_val.object {
            capability_obj := cap_val.object;

            resolve_arg := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
            reject_arg  := ifx arguments.count > 1 arguments[1] else Value.{ type = .UNDEFINED };

            found_res, res_val := lookup_property(vm, capability_obj, "__resolve");
            found_rej, rej_val := lookup_property(vm, capability_obj, "__reject");

            if found_res && res_val.type != .UNDEFINED {
                throw_exception(vm, "TypeError: Promise resolve function already set");
                return .{};
            }
            if found_rej && rej_val.type != .UNDEFINED {
                throw_exception(vm, "TypeError: Promise reject function already set");
                return .{};
            }

            set_object_property(vm, capability_obj, "__resolve", resolve_arg);
            set_object_property(vm, capability_obj, "__reject", reject_arg);
        }
    }
    return .{};
}

create_promise_capability_record :: (vm: *Vm, constructor_val: Value) -> (success: bool, capability: Promise_Capability) {
    if !is_constructor(vm, constructor_val) {
        throw_exception(vm, "TypeError: Promise constructor is not a constructor");
        return false, .{};
    }

    capability_obj := allocate_object(vm);
    set_object_property(vm, capability_obj, "__resolve", .{ type = .UNDEFINED });
    set_object_property(vm, capability_obj, "__reject", .{ type = .UNDEFINED });

    executor_obj := allocate_object(vm);
    executor_obj.is_not_constructor = true;
    executor_obj.prototype = vm.function_prototype;
    set_object_property(vm, executor_obj, "__capability", .{ type = .OBJECT, object = capability_obj });

    set_object_property(vm, executor_obj, "length", .{ type = .NUMBER, number = 2.0 });
    set_object_property(vm, executor_obj, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, executor_obj, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_obj, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_obj, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, executor_obj, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_obj, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, executor_obj, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    executor_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = get_capabilities_executor,
        object          = executor_obj,
    };

    promise_val := call_value(vm, .{}, constructor_val, .[ executor_val ], is_new = true);
    if vm.has_exception return false, .{};

    found_res, resolve_fn := lookup_property(vm, capability_obj, "__resolve");
    found_rej, reject_fn  := lookup_property(vm, capability_obj, "__reject");

    if !found_res || (resolve_fn.type != .FUNCTION && resolve_fn.type != .NATIVE_FUNCTION && !(resolve_fn.type == .OBJECT && resolve_fn.object && resolve_fn.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: Promise capability resolve is not a function");
        return false, .{};
    }

    if !found_rej || (reject_fn.type != .FUNCTION && reject_fn.type != .NATIVE_FUNCTION && !(reject_fn.type == .OBJECT && reject_fn.object && reject_fn.object.kind == .PROXY)) {
        throw_exception(vm, "TypeError: Promise capability reject is not a function");
        return false, .{};
    }

    cap: Promise_Capability;
    cap.promise = promise_val;
    cap.resolve = resolve_fn;
    cap.reject  = reject_fn;

    return true, cap;
}

promise_static_resolve :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Promise.resolve called on non-object");
        return .{};
    }

    x := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

    if x.type == .OBJECT && x.object && x.object.kind == .PROMISE {
        found, ctor := lookup_property(vm, x.object, "constructor");
        if found && values_strict_equal(ctor, this) {
            return x;
        }
    }

    if this.object == vm.current_native_callee.object {
        p := allocate_promise(vm);
        promise_resolve_inner(vm, p, x);
        return p;
    }

    success, capability := create_promise_capability_record(vm, this);
    if !success return .{};

    call_value(vm, .{}, capability.resolve, .[ x ]);
    if vm.has_exception return .{};

    return capability.promise;
}

promise_static_reject :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Promise.reject called on non-object");
        return .{};
    }

    r := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };

    if this.object == vm.current_native_callee.object {
        p := allocate_promise(vm);
        promise_reject_inner(vm, p, r);
        return p;
    }

    success, capability := create_promise_capability_record(vm, this);
    if !success return .{};

    call_value(vm, .{}, capability.reject, .[ r ]);
    if vm.has_exception return .{};

    return capability.promise;
}

promise_static_all :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result_promise := allocate_promise(vm);

    arr_val := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    if arr_val.type != .ARRAY && (arr_val.type != .OBJECT || !arr_val.object) {
        promise_resolve_inner(vm, result_promise, .{ type = .ARRAY, object = allocate_object(vm) });
        return result_promise;
    }

    elements: [..] Value;
    elements.allocator = temp;
    if arr_val.object {
        for arr_val.object.elements {
            if it.type != .EMPTY array_add(*elements, it);
        }
    }

    if elements.count == 0 {
        promise_resolve_inner(vm, result_promise, .{ type = .ARRAY, object = allocate_object(vm) });
        return result_promise;
    }

    promise_resolve_inner(vm, result_promise, arr_val);
    return result_promise;
}

promise_static_race :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result_promise := allocate_promise(vm);
    return result_promise;
}