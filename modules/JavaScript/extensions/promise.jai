init_vm_promise :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Promise", promise_constructor, length = 1.0);
    if !object return;
}

promise_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);

    object.kind           = .PROMISE;
    object.promise_status = .PENDING;

    result := Value.{ type = .OBJECT, object = object };

    if arguments.count > 0 {
        executor := arguments[0];

        resolve_object := allocate_object(vm);

        set_object_property(vm, resolve_object, "__promise", result);

        resolve_value := Value.{
            type            = .NATIVE_FUNCTION,
            native_function = promise_resolve,
            object          = resolve_object,
        };

        exec_arguments: [1] Value = .[
            resolve_value,
        ];

        call_value(vm, .{}, executor, exec_arguments);
    }

    add_instance_method(vm, object, "then", promise_then);

    return result;
}

promise_resolve :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .NATIVE_FUNCTION && this.object {
        found, promise_value := lookup_property(vm, this.object, "__promise");

        if found && promise_value.type == .OBJECT && promise_value.object.kind == .PROMISE {
            promise_object := promise_value.object;

            if promise_object.promise_status == .PENDING {
                value := ifx arguments.count > 0 arguments[0] else Value.{};

                promise_object.promise_status = .FULFILLED;
                promise_object.promise_result = value;

                for promise_object.promise_then_callbacks {
                    task := Microtask.{
                        callback = it,
                        arg      = value,
                    };

                    array_add(*vm.microtask_queue, task);
                }
            }
        }
    }

    return .{};
}

promise_reaction_job :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .NATIVE_FUNCTION && this.object && this.object.fields.count >= 4 {
        result_promise := this.object.fields[0];
        on_fulfilled   := this.object.fields[1];
        on_rejected    := this.object.fields[2];
        parent_promise := this.object.fields[3];

        arg := ifx arguments.count > 0 arguments[0] else Value.{};

        is_rejected := false;
        if parent_promise.type == .OBJECT && parent_promise.object.kind == .PROMISE {
            is_rejected = (parent_promise.object.promise_status == .REJECTED);
        }

        handler := ifx is_rejected on_rejected else on_fulfilled;

        if handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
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
    if this.type != .OBJECT || this.object.kind != .PROMISE {
        return .{};
    }

    promise_object := this.object;

    result_promise := promise_constructor(vm, .{}, .[], true);

    on_fulfilled := ifx arguments.count > 0 arguments[0] else Value.{ type = .UNDEFINED };
    on_rejected  := ifx arguments.count > 1 arguments[1] else Value.{ type = .UNDEFINED };

    reaction_object := allocate_object(vm);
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
            arg      = promise_object.promise_result,
        };
        array_add(*vm.microtask_queue, task);
    } else {
        array_add(*promise_object.promise_then_callbacks, reaction_val);
    }

    return result_promise;
}