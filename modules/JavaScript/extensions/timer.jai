#scope_module

init_vm_timer :: (vm: *Vm) {
    add_global_object(vm, "setTimeout",    timer_set_timeout,   length = 1.0, has_prototype = false);
    add_global_object(vm, "clearTimeout",  timer_clear_timeout, length = 1.0, has_prototype = false);
    add_global_object(vm, "setInterval",  timer_set_interval,  length = 1.0, has_prototype = false);
    add_global_object(vm, "clearInterval", timer_clear_timeout, length = 1.0, has_prototype = false);
}

#scope_file

add_timer :: (vm: *Vm, arguments: [] Value, is_interval: bool) -> Value {
    if arguments.count < 1 {
        throw_exception(vm, "Timer requires a callback argument");
        return .{};
    }

    callback := arguments[0];
    if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION {
        throw_exception(vm, "Timer callback must be a function");
        return .{};
    }

    delay_ms: float64 = 0;
    if arguments.count >= 2 {
        if arguments[1].type == .NUMBER {
            delay_ms = arguments[1].number;
        }
    }

    if delay_ms < 0 delay_ms = 0;

    timer_arguments: [..] Value;
    for argument_index: 2..arguments.count - 1 {
        array_add(*timer_arguments, arguments[argument_index]);
    }

    vm.timer_id_counter += 1;
    timer_id := vm.timer_id_counter;

    now := seconds_since_init();

    timer := Timer.{
        timer_id = timer_id,
        callback = callback,
        arguments = timer_arguments,
        trigger_time = now + delay_ms / 1000.0,
        is_interval = is_interval,
        interval_ms = delay_ms,
    };

    array_add(*vm.timer_queue, timer);

    return .{ type = .NUMBER, number = cast(float64) timer_id };
}

timer_set_timeout :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return add_timer(vm, arguments, false);
}

timer_set_interval :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return add_timer(vm, arguments, true);
}

timer_clear_timeout :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 1 return .{};
    if arguments[0].type != .NUMBER return .{};

    timer_id := cast(int) arguments[0].number;

    for vm.timer_queue {
        if it.timer_id == timer_id {
            array_free(it.arguments);
            array_unordered_remove_by_index(*vm.timer_queue, it_index);
            break;
        }
    }

    return .{};
}
