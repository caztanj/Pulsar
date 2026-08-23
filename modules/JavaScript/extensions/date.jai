init_vm_date :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Date", date_constructor, *vm.date_prototype, length = 7.0);
    if !object return;

    prototype.kind = .DATE;

    add_instance_method(vm, prototype, "getTime",              date_get_time);
    add_instance_method(vm, prototype, "valueOf",              date_get_time);
    add_instance_method(vm, prototype, "getTimezoneOffset",   date_get_timezone_offset);
    add_instance_method(vm, prototype, "getFullYear",          date_get_full_year);
    add_instance_method(vm, prototype, "getMonth",        date_get_month);
    add_instance_method(vm, prototype, "getDate",         date_get_date);
    add_instance_method(vm, prototype, "getHours",        date_get_hours);
    add_instance_method(vm, prototype, "getMinutes",      date_get_minutes);
    add_instance_method(vm, prototype, "getSeconds",      date_get_seconds);
    add_instance_method(vm, prototype, "getMilliseconds", date_get_milliseconds);
    add_instance_method(vm, prototype, "toString",             date_to_string);
    add_instance_method(vm, prototype, "toISOString",          date_to_iso_string);
    add_instance_method(vm, prototype, "@@Symbol.toPrimitive", date_to_primitive);

    add_static_method(vm, object, "now",   date_now);
    add_static_method(vm, object, "parse", date_parse);
    add_static_method(vm, object, "UTC",   date_utc);
}

is_leap_year :: (year: int) -> bool {
    return (year % 4 == 0) && (year % 100 != 0 || year % 400 == 0);
}

floor_div :: (dividend: int, divisor: int) -> int {
    result := dividend / divisor;
    remainder := dividend % divisor;

    if (remainder != 0) && ((dividend < 0) != (divisor < 0)) result -= 1;

    return result;
}

days_from_year :: (year: int) -> int {
    return 365 * (year - 1970) + floor_div(year - 1969, 4) - floor_div(year - 1901, 100) + floor_div(year - 1601, 400);
}

days_before_month :: (month: int, is_leap: bool) -> int {
    MONTH_DAYS :: int.[0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];

    days := MONTH_DAYS[month];

    if month >= 2 && is_leap days += 1;

    return days;
}

get_local_timezone_offset_millis :: () -> float64 {
    now := current_time_consensus();
    calendar_utc := to_calendar(now, .UTC);
    calendar_local := to_calendar(now, .LOCAL);
    return cast(float64) (calendar_local.hour - calendar_utc.hour) * 3600000.0 + cast(float64) (calendar_local.minute - calendar_utc.minute) * 60000.0;
}

get_local_date_components :: (milliseconds: float64) -> Date_Components {
    return millis_to_components(milliseconds + get_local_timezone_offset_millis());
}

compute_date_millis :: (year_input: int, month_input: int, day_input: int, hour_input: int, minute_input: int, second_input: int, millisecond_input: int, zone: Time_Zone) -> float64 {
    year := year_input;
    month := month_input;

    extra_years := floor_div(month, 12);
    month = month % 12;

    if month < 0 month += 12;

    year += extra_years;

    if abs(year) > 285616 return FLOAT64_NAN;

    is_leap := is_leap_year(year);
    total_days := days_from_year(year) + days_before_month(month, is_leap) + (day_input - 1);
    total_milliseconds := cast(float64) total_days * 86400000.0 + cast(float64) hour_input * 3600000.0 + cast(float64) minute_input * 60000.0 + cast(float64) second_input * 1000.0 + cast(float64) millisecond_input;

    if zone == .LOCAL {
        total_milliseconds -= get_local_timezone_offset_millis();
    }

    return total_milliseconds;
}

parse_date_string :: (input_string: string) -> float64, bool {
    trimmed_string := trim(input_string);
    if trimmed_string.count == 0 return FLOAT64_NAN, false;

    index := 0;
    sign  := 1;

    if trimmed_string[index] == "-" {
        sign = -1;
        index += 1;
    } else if trimmed_string[index] == "+" {
        sign = 1;
        index += 1;
    }

    year_digits := 0;
    year_value := 0;

    while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
        year_value = year_value * 10 + cast(int)(trimmed_string[index] - "0");
        year_digits += 1;
        index += 1;
    }

    if year_digits == 0 return FLOAT64_NAN, false;
    if sign == -1 && year_value == 0 return FLOAT64_NAN, false;

    year := sign * year_value;

    month       := 1;
    day         := 1;
    hour        := 0;
    minute      := 0;
    second      := 0;
    millisecond := 0;

    is_date_only := true;
    is_utc       := true;

    if index < trimmed_string.count && trimmed_string[index] == "-" {
        index += 1;
        month_value := 0;
        month_digits := 0;

        while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
            month_value = month_value * 10 + cast(int)(trimmed_string[index] - "0");
            month_digits += 1;
            index += 1;
        }

        if month_digits > 0 month = month_value;

        if index < trimmed_string.count && trimmed_string[index] == "-" {
            index += 1;
            day_value := 0;
            day_digits := 0;

            while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                day_value = day_value * 10 + cast(int)(trimmed_string[index] - "0");
                day_digits += 1;
                index += 1;
            }

            if day_digits > 0 day = day_value;
        }
    }

    if index < trimmed_string.count && (trimmed_string[index] == "T" || trimmed_string[index] == "t" || trimmed_string[index] == " ") {
        is_date_only = false;
        is_utc = false;
        index += 1;

        hour_value := 0;

        while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
            hour_value = hour_value * 10 + cast(int)(trimmed_string[index] - "0");
            index += 1;
        }

        hour = hour_value;

        if index < trimmed_string.count && trimmed_string[index] == ":" {
            index += 1;
            minute_value := 0;

            while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                minute_value = minute_value * 10 + cast(int)(trimmed_string[index] - "0");
                index += 1;
            }

            minute = minute_value;

            if index < trimmed_string.count && trimmed_string[index] == ":" {
                index += 1;
                second_value := 0;

                while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                    second_value = second_value * 10 + cast(int)(trimmed_string[index] - "0");
                    index += 1;
                }

                second = second_value;

                if index < trimmed_string.count && trimmed_string[index] == "." {
                    index += 1;

                    millisecond_value := 0;
                    millisecond_digits := 0;

                    while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                        if millisecond_digits < 3 millisecond_value = millisecond_value * 10 + cast(int)(trimmed_string[index] - "0");

                        millisecond_digits += 1;
                        index += 1;
                    }

                    if      millisecond_digits == 1 millisecond_value *= 100;
                    else if millisecond_digits == 2 millisecond_value *= 10;

                    millisecond = millisecond_value;
                }
            }
        }
    }

    if index < trimmed_string.count {
        if trimmed_string[index] == "Z" || trimmed_string[index] == "z" {
            is_utc = true;
            index += 1;
        } else if trimmed_string[index] == "+" || trimmed_string[index] == "-" {
            is_utc = true;
            timezone_sign := ifx trimmed_string[index] == "-" then -1 else 1;
            index += 1;
            timezone_hours := 0;

            while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                timezone_hours = timezone_hours * 10 + cast(int)(trimmed_string[index] - "0");
                index += 1;
            }

            timezone_minutes := 0;

            if index < trimmed_string.count && trimmed_string[index] == ":" {
                index += 1;

                while index < trimmed_string.count && trimmed_string[index] >= "0" && trimmed_string[index] <= "9" {
                    timezone_minutes = timezone_minutes * 10 + cast(int)(trimmed_string[index] - "0");
                    index += 1;
                }
            }

            minute -= timezone_sign * timezone_minutes;
            hour -= timezone_sign * timezone_hours;
        }
    }

    if is_date_only is_utc = true;

    milliseconds := compute_date_millis(year, month - 1, day, hour, minute, second, millisecond, ifx is_utc then .UTC else .LOCAL);

    if isnan(milliseconds) return FLOAT64_NAN, false;

    return milliseconds, true;
}

date_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        now      := current_time_consensus();
        calendar := to_calendar(now, .LOCAL);

        month_string := ifx calendar.month_starting_at_0 >= 0 && calendar.month_starting_at_0 < 12 then MONTH_NAMES[calendar.month_starting_at_0] else "Jan";
        day_string   := ifx calendar.day_of_week_starting_at_0 >= 0 && calendar.day_of_week_starting_at_0 < 7 then DAY_NAMES[calendar.day_of_week_starting_at_0] else "Sun";

        formatted_string := tprint("% % % % %:%:% GMT", day_string, month_string, formatInt(calendar.day_of_month_starting_at_0 + 1, minimum_digits = 2), calendar.year, formatInt(calendar.hour, minimum_digits = 2), formatInt(calendar.minute, minimum_digits = 2), formatInt(calendar.second, minimum_digits = 2));

        return .{ type = .STRING, s = formatted_string };
    }

    milliseconds: float64;

    if arguments.count == 0 {
        now          := current_time_consensus();
        milliseconds  = to_float64_seconds(now - APOLLO_TIME_FOR_JAN_1_1970) * 1000.0;
    } else if arguments.count == 1 {
        argument := arguments[0];

        if argument.type == .STRING {
            parsed_milliseconds, success := parse_date_string(argument.s);
            if success {
                milliseconds = parsed_milliseconds;
            } else {
                milliseconds = FLOAT64_NAN;
            }
        } else if argument.type == .OBJECT && argument.object.kind == .DATE {
            milliseconds = argument.object.primitive_value.number;
        } else {
            primitive := to_primitive(vm, argument, .DEFAULT);

            if vm.has_exception return .{};

            if primitive.type == .STRING {
                parsed_milliseconds, success := parse_date_string(primitive.s);
                if success {
                    milliseconds = parsed_milliseconds;
                } else {
                    milliseconds = FLOAT64_NAN;
                }
            } else {
                milliseconds = abstract_to_number(vm, primitive);
                if vm.has_exception return .{};
            }
        }
    } else {
        year_value := abstract_to_number(vm, arguments[0]);
        if vm.has_exception return .{};

        month_value := abstract_to_number(vm, arguments[1]);
        if vm.has_exception return .{};

        day_value: float64 = 1.0;
        if arguments.count > 2 {
            day_value = abstract_to_number(vm, arguments[2]);
            if vm.has_exception return .{};
        }

        hour_value: float64 = 0.0;
        if arguments.count > 3 {
            hour_value = abstract_to_number(vm, arguments[3]);
            if vm.has_exception return .{};
        }

        minute_value: float64 = 0.0;
        if arguments.count > 4 {
            minute_value = abstract_to_number(vm, arguments[4]);
            if vm.has_exception return .{};
        }

        second_value: float64 = 0.0;
        if arguments.count > 5 {
            second_value = abstract_to_number(vm, arguments[5]);
            if vm.has_exception return .{};
        }

        millisecond_value: float64 = 0.0;
        if arguments.count > 6 {
            millisecond_value = abstract_to_number(vm, arguments[6]);
            if vm.has_exception return .{};
        }

        if isnan(year_value) || isnan(month_value) || isnan(day_value) || isnan(hour_value) || isnan(minute_value) || isnan(second_value) || isnan(millisecond_value) ||
           isinf(year_value) || isinf(month_value) || isinf(day_value) || isinf(hour_value) || isinf(minute_value) || isinf(second_value) || isinf(millisecond_value) {
            milliseconds = FLOAT64_NAN;
        } else {
            year := cast(int) year_value;

            if year >= 0 && year <= 99 year += 1900;

            month       := cast(int) month_value;
            day         := cast(int) day_value;
            hour        := cast(int) hour_value;
            minute      := cast(int) minute_value;
            second      := cast(int) second_value;
            millisecond := cast(int) millisecond_value;

            milliseconds = compute_date_millis(year, month, day, hour, minute, second, millisecond, .LOCAL);
        }
    }

    if isnan(milliseconds) || isinf(milliseconds) || milliseconds > 8640000000000000.0 || milliseconds < -8640000000000000.0 {
        milliseconds = FLOAT64_NAN;
    } else {
        milliseconds = cast(float64) cast(s64) milliseconds;
    }

    success, prototype := get_prototype_from_constructor(vm, this, vm.date_prototype);
    if !success return .{};

    date_object := allocate_object(vm);

    date_object.kind             = .DATE;
    date_object.primitive_value  = .{ type = .NUMBER, number = milliseconds };
    date_object.prototype        = prototype;

    return .{ type = .OBJECT, object = date_object };
}

date_parse :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = FLOAT64_NAN };

    date_string := value_to_string(vm, arguments[0]);
    if vm.has_exception return .{};

    milliseconds, success := parse_date_string(date_string);
    if !success return .{ type = .NUMBER, number = FLOAT64_NAN };

    return .{ type = .NUMBER, number = milliseconds };
}

date_utc :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = FLOAT64_NAN };

    year_value := abstract_to_number(vm, arguments[0]);

    if vm.has_exception return .{};

    month_value := ifx arguments.count > 1 then abstract_to_number(vm, arguments[1]) else 0.0;
    if vm.has_exception return .{};

    day_value: float64 = 1.0;
    if arguments.count > 2 {
        day_value = abstract_to_number(vm, arguments[2]);
        if vm.has_exception return .{};
    }

    hour_value: float64 = 0.0;
    if arguments.count > 3 {
        hour_value = abstract_to_number(vm, arguments[3]);
        if vm.has_exception return .{};
    }

    minute_value: float64 = 0.0;
    if arguments.count > 4 {
        minute_value = abstract_to_number(vm, arguments[4]);
        if vm.has_exception return .{};
    }

    second_value: float64 = 0.0;
    if arguments.count > 5 {
        second_value = abstract_to_number(vm, arguments[5]);
        if vm.has_exception return .{};
    }

    millisecond_value: float64 = 0.0;
    if arguments.count > 6 {
        millisecond_value = abstract_to_number(vm, arguments[6]);
        if vm.has_exception return .{};
    }

    if isnan(year_value) || isnan(month_value) || isnan(day_value) || isnan(hour_value) || isnan(minute_value) || isnan(second_value) || isnan(millisecond_value) ||
       isinf(year_value) || isinf(month_value) || isinf(day_value) || isinf(hour_value) || isinf(minute_value) || isinf(second_value) || isinf(millisecond_value) {
        return .{ type = .NUMBER, number = FLOAT64_NAN };
    }

    year := cast(int) year_value;

    if year >= 0 && year <= 99 year += 1900;

    month       := cast(int) month_value;
    day         := cast(int) day_value;
    hour        := cast(int) hour_value;
    minute      := cast(int) minute_value;
    second      := cast(int) second_value;
    millisecond := cast(int) millisecond_value;

    milliseconds := compute_date_millis(year, month, day, hour, minute, second, millisecond, .UTC);

    return .{ type = .NUMBER, number = milliseconds };
}

date_now :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    now          := current_time_consensus();
    milliseconds := to_float64_seconds(now - APOLLO_TIME_FOR_JAN_1_1970) * 1000.0;

    return .{ type = .NUMBER, number = milliseconds };
}

get_date_milliseconds :: (this: Value) -> float64 {
    if this.type == .OBJECT && this.object.kind == .DATE return this.object.primitive_value.number;

    return 0.0;
}

get_apollo_from_millis :: (milliseconds: float64) -> Apollo_Time {
    difference := milliseconds_to_apollo(cast(s64) milliseconds);

    return APOLLO_TIME_FOR_JAN_1_1970 + difference;
}

Date_Components :: struct {
    year: int;
    month: int;       // 0..11
    day: int;         // 1..31
    day_of_week: int; // 0..6 (Sun=0, Mon=1, ...)
    hour: int;        // 0..23
    minute: int;      // 0..59
    second: int;      // 0..59
    millisecond: int; // 0..999
}

millis_to_components :: (milliseconds: float64) -> Date_Components {
    components: Date_Components;

    if isnan(milliseconds) return components;

    day := cast(int) floor(milliseconds / 86400000.0);
    time := cast(int) fmod_cycling(milliseconds, 86400000.0);

    if time < 0 time += 86400000;

    components.hour        = time / 3600000;
    time                   = time % 3600000;
    components.minute      = time / 60000;
    time                   = time % 60000;
    components.second      = time / 1000;
    components.millisecond = time % 1000;

    day_of_week := (day + 4) % 7;

    if day_of_week < 0 day_of_week += 7;

    components.day_of_week = day_of_week;

    year := 1970 + cast(int) floor(cast(float64) day / 365.2425);

    while days_from_year(year + 1) <= day year += 1;
    while days_from_year(year) > day year -= 1;

    components.year = year;

    day_in_year := day - days_from_year(year);
    is_leap     := is_leap_year(year);

    month := 11;

    while month > 0 && days_before_month(month, is_leap) > day_in_year month -= 1;

    components.month = month;
    components.day   = day_in_year - days_before_month(month, is_leap) + 1;

    return components;
}

format_year_string :: (year: int) -> string {
    if year < 0 {
        return tprint("-%", formatInt(-year, minimum_digits = 4));
    } else {
        return tprint("%", formatInt(year, minimum_digits = 4));
    }
}

date_get_time :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return .{ type = .NUMBER, number = get_date_milliseconds(this) };
}

date_get_timezone_offset :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    now                     := current_time_consensus();
    calendar_utc            := to_calendar(now, .UTC);
    calendar_local          := to_calendar(now, .LOCAL);
    timezone_offset_minutes := cast(float64) ((calendar_utc.hour - calendar_local.hour) * 60 + (calendar_utc.minute - calendar_local.minute));

    return .{ type = .NUMBER, number = timezone_offset_minutes };
}

date_get_full_year :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.year };
}

date_get_month :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.month };
}

date_get_date :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.day };
}

date_get_hours :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.hour };
}

date_get_minutes :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.minute };
}

date_get_seconds :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.second };
}

date_get_milliseconds :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) return .{ type = .NUMBER, number = FLOAT64_NAN };

    components := get_local_date_components(milliseconds);

    return .{ type = .NUMBER, number = cast(float64) components.millisecond };
}

date_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) {
        s := copy_string("Invalid Date");
        table_set(*vm.allocated_strings, s.data, .{ s = s, marked = false });
        return .{ type = .STRING, s = s };
    }

    components := get_local_date_components(milliseconds);

    month_string := ifx components.month >= 0 && components.month < 12 then MONTH_NAMES[components.month] else "Jan";
    day_string   := ifx components.day_of_week >= 0 && components.day_of_week < 7 then DAY_NAMES[components.day_of_week] else "Sun";
    year_string  := format_year_string(components.year);

    formatted_string := sprint("% % % % %:%:% GMT", day_string, month_string, formatInt(components.day, minimum_digits = 2), year_string, formatInt(components.hour, minimum_digits = 2), formatInt(components.minute, minimum_digits = 2), formatInt(components.second, minimum_digits = 2));

    table_set(*vm.allocated_strings, formatted_string.data, .{ s = formatted_string, marked = false });

    return .{ type = .STRING, s = formatted_string };
}

date_to_iso_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    milliseconds := get_date_milliseconds(this);

    if isnan(milliseconds) || isinf(milliseconds) {
        throw_exception(vm, "RangeError: Invalid time value");
        return .{};
    }

    components := millis_to_components(milliseconds);
    year_string := format_year_string(components.year);

    formatted_string := sprint("%-%-%T%:%:%.%Z", year_string, formatInt(components.month + 1, minimum_digits = 2), formatInt(components.day, minimum_digits = 2), formatInt(components.hour, minimum_digits = 2), formatInt(components.minute, minimum_digits = 2), formatInt(components.second, minimum_digits = 2), formatInt(components.millisecond, minimum_digits = 3));

    table_set(*vm.allocated_strings, formatted_string.data, .{ s = formatted_string, marked = false });

    return .{ type = .STRING, s = formatted_string };
}

date_to_primitive :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if (this.type != .OBJECT && this.type != .ARRAY && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION) || !this.object {
        throw_exception(vm, "TypeError: Date.prototype[Symbol.toPrimitive] called on non-object");
        return .{};
    }

    if arguments.count == 0 || arguments[0].type != .STRING {
        throw_exception(vm, "TypeError: Invalid hint for Date.prototype[Symbol.toPrimitive]");
        return .{};
    }

    hint := arguments[0].s;
    if hint != "string" && hint != "number" && hint != "default" {
        throw_exception(vm, "TypeError: Invalid hint for Date.prototype[Symbol.toPrimitive]");
        return .{};
    }

    try_first := ifx hint == "number" then "number" else "string";

    if try_first == "string" {
        found_to_string_function, to_string_function_value := lookup_property(vm, this.object, "toString");
        if vm.has_exception return .{};
        if found_to_string_function && (to_string_function_value.type == .FUNCTION || to_string_function_value.type == .NATIVE_FUNCTION) {
            result := call_value(vm, this, to_string_function_value, .[]);

            if vm.has_exception return .{};
            if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
        }

        found_value_of_function, value_of_function_value := lookup_property(vm, this.object, "valueOf");
        if vm.has_exception return .{};
        if found_value_of_function && (value_of_function_value.type == .FUNCTION || value_of_function_value.type == .NATIVE_FUNCTION) {
            result := call_value(vm, this, value_of_function_value, .[]);

            if vm.has_exception return .{};
            if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
        }
    } else {
        found_value_of_function, value_of_function_value := lookup_property(vm, this.object, "valueOf");
        if vm.has_exception return .{};
        if found_value_of_function && (value_of_function_value.type == .FUNCTION || value_of_function_value.type == .NATIVE_FUNCTION) {
            result := call_value(vm, this, value_of_function_value, .[]);

            if vm.has_exception return .{};
            if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
        }

        found_to_string_function, to_string_function_value := lookup_property(vm, this.object, "toString");
        if vm.has_exception return .{};
        if found_to_string_function && (to_string_function_value.type == .FUNCTION || to_string_function_value.type == .NATIVE_FUNCTION) {
            result := call_value(vm, this, to_string_function_value, .[]);

            if vm.has_exception return .{};
            if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
        }
    }

    throw_exception(vm, "TypeError: Cannot convert Date to primitive");
    return .{};
}

MONTH_NAMES :: string.["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
DAY_NAMES   :: string.["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];