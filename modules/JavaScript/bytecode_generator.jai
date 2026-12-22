generate_bytecode :: (ast: *Ast_Program, program: *Bytecode_Program = null) -> *Bytecode_Program {
    generator: Bytecode_Generator;
    generator.function_scope = New(Lexical_Scope,, temp);
    generator.function_scope.variables.allocator = temp;
    generator.function_scope.indices.allocator = temp;
    generator.function_scope.is_const.allocator = temp;
    generator.current_scope = generator.function_scope;
    generator.locals.allocator = temp;
    generator.loop_stack.allocator = temp;

    if program {
        generator.program = program;
    } else {
        generator.program = New(Bytecode_Program);

        add_global(*generator, "globalThis", is_declared = true);
        add_global(*generator, "Object", is_declared = true);
        add_global(*generator, "Function", is_declared = true);
        add_global(*generator, "Array", is_declared = false);
        add_global(*generator, "Number", is_declared = true);
        add_global(*generator, "String", is_declared = true);
        add_global(*generator, "Boolean", is_declared = true);
        add_global(*generator, "Symbol", is_declared = true);
        add_global(*generator, "BigInt", is_declared = false);
        add_global(*generator, "Math", is_declared = true);
        add_global(*generator, "JSON", is_declared = true);
        add_global(*generator, "Promise", is_declared = true);
        add_global(*generator, "RegExp", is_declared = true);
        add_global(*generator, "Date", is_declared = true);
        add_global(*generator, "Map", is_declared = true);
        add_global(*generator, "Set", is_declared = true);
        add_global(*generator, "WeakMap", is_declared = true);
        add_global(*generator, "WeakSet", is_declared = true);
        add_global(*generator, "ArrayBuffer", is_declared = false);
        add_global(*generator, "SharedArrayBuffer", is_declared = true);
        add_global(*generator, "DataView", is_declared = true);
        add_global(*generator, "Float32Array", is_declared = true);
        add_global(*generator, "Float64Array", is_declared = true);
        add_global(*generator, "Int8Array", is_declared = true);
        add_global(*generator, "Int16Array", is_declared = true);
        add_global(*generator, "Int32Array", is_declared = true);
        add_global(*generator, "Uint8Array", is_declared = true);
        add_global(*generator, "Uint16Array", is_declared = true);
        add_global(*generator, "Uint32Array", is_declared = true);
        add_global(*generator, "Uint8ClampedArray", is_declared = true);
        add_global(*generator, "BigInt64Array", is_declared = true);
        add_global(*generator, "BigUint64Array", is_declared = true);
        add_global(*generator, "Error", is_declared = true);
        add_global(*generator, "TypeError", is_declared = true);
        add_global(*generator, "ReferenceError", is_declared = true);
        add_global(*generator, "SyntaxError", is_declared = true);
        add_global(*generator, "RangeError", is_declared = true);
        add_global(*generator, "URIError", is_declared = true);
        add_global(*generator, "EvalError", is_declared = true);
        add_global(*generator, "AggregateError", is_declared = false);
        add_global(*generator, "eval", is_declared = true);
        add_global(*generator, "parseInt", is_declared = true);
        add_global(*generator, "parseFloat", is_declared = true);
        add_global(*generator, "isNaN", is_declared = true);
        add_global(*generator, "isFinite", is_declared = true);
        add_global(*generator, "encodeURI", is_declared = true);
        add_global(*generator, "encodeURIComponent", is_declared = true);
        add_global(*generator, "decodeURI", is_declared = true);
        add_global(*generator, "decodeURIComponent", is_declared = true);
        add_global(*generator, "console", is_declared = true);
        add_global(*generator, "Realm", is_declared = true);
        add_global(*generator, "print", is_declared = true);
        add_global(*generator, "true", is_declared = true);
        add_global(*generator, "false", is_declared = true);
        add_global(*generator, "undefined", is_declared = true);
        add_global(*generator, "null", is_declared = true);
        add_global(*generator, "Infinity", is_declared = true);
        add_global(*generator, "NaN", is_declared = true);
        add_global(*generator, "HttpServer", is_declared = true);
        add_global(*generator, "fetch", is_declared = true);
        add_global(*generator, "Reflect", is_declared = true);
        add_global(*generator, "Proxy", is_declared = true);
        add_global(*generator, "DisposableStack", is_declared = true);
        add_global(*generator, "AsyncDisposableStack", is_declared = false);
        add_global(*generator, "Atomics", is_declared = false);
        add_global(*generator, "FinalizationRegistry", is_declared = false);
        add_global(*generator, "WeakRef", is_declared = false);
    }

    main_function: *Bytecode_Function;
    if program {
        for program.functions {
            if it.name == "main" {
                main_function = it;
                break;
            }
        }
    }

    if !main_function {
        main_function = New(Bytecode_Function);

        main_function.name = copy_string("main");
        main_function.flags |= .TOP_LEVEL;

        array_add(*generator.program.functions, main_function);
    }

    generator.current_function = main_function;

    if has_strict_directive(ast.statements) {
        generator.is_strict = true;
        main_function.flags |= .IS_STRICT;
    }

    for ast.statements collect_globals(*generator, it, is_top_level = true);
    for ast.statements if it && it.kind == .FUNCTION_DECLARATION emit_statement(*generator, it);
    for ast.statements if it && it.kind != .FUNCTION_DECLARATION emit_statement(*generator, it);

    main_function.locals_count = max(main_function.locals_count, generator.next_register);

    compile_deferred_functions(*generator);

    if generator.has_error {
        generator.program.has_error = true;
        generator.program.error_message = generator.error_message;
    }

    return generator.program;
}

deinit :: (program: *Bytecode_Program) {
    if !program return;

    for program.functions {
        array_free(it.instructions);
        array_free(it.locals);

        if it.name.data free(it.name.data);

        free(it);
    }

    for * info: program.direct_eval_infos {
        for name: info.parameter_names if name.data free(name.data);
        for name: info.lexical_names if name.data free(name.data);
        for name: info.local_names if name.data free(name.data);
        array_free(info.parameter_names);
        array_free(info.lexical_names);
        array_free(info.local_names);
        array_free(info.local_registers);
        array_free(info.local_levels);
    }

    for program.constants {
        if it.type == .BIGINT && it.big_integer && it.big_integer.magic == 0 {
            free(it.big_integer);
        }
    }

    array_free(program.functions);
    array_free(program.constants);
    array_free(program.globals);
    array_free(program.declared_globals);
    array_free(program.lexical_globals);
    array_free(program.script_var_globals);
    array_free(program.property_names);
    array_free(program.deferred_functions);
    array_free(program.direct_eval_infos);

    deinit(*program.property_names_hash);

    free(program);
}

print :: (program: *Bytecode_Program) {
    print("Constants (%):\n", program.constants.count);
    for program.constants print("  [%] %\n", it_index, it);

    print("Globals (%):\n", program.globals.count);
    for program.globals print("  [%] %\n", it_index, it);

    print("Property Names (%):\n", program.property_names.count);
    for program.property_names print("  [%] %\n", it_index, it);

    print("Functions (%):\n", program.functions.count);
    for function: program.functions {
        print("  Function [%] '%' (arguments: %, locals: %):\n", it_index, function.name, function.arguments_count, function.locals_count);

        if function.locals.count > 0 {
            print("    Locals:\n");
            for function.locals print("      [%] %\n", it_index, it);
        }

        for instruction, index: function.instructions {
            print("    [%]", index);

            if #complete instruction.op_code == {
                case .LOAD_CONST;         print(" LOAD_CONST         dest: R%, imm: % (value: %)", instruction.dest, instruction.imm, program.constants[instruction.imm]);
                case .LOAD_GLOBAL;        print(" LOAD_GLOBAL        dest: R%, imm: % (name: %)", instruction.dest, instruction.imm, program.globals[instruction.imm]);
                case .LOAD_GLOBAL_SAFE;   print(" LOAD_GLOBAL_SAFE   dest: R%, imm: % (name: %)", instruction.dest, instruction.imm, program.globals[instruction.imm]);
                case .STORE_GLOBAL;       print(" STORE_GLOBAL       arg1: R%, imm: % (name: %)", instruction.arg1, instruction.imm, program.globals[instruction.imm]);
                case .LOAD_LOCAL;         print(" LOAD_LOCAL         dest: R%, imm: %", instruction.dest, instruction.imm);
                case .STORE_LOCAL;        print(" STORE_LOCAL        arg1: R%, imm: %", instruction.arg1, instruction.imm);
                case .ADD;                print(" ADD                dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .SUB;                print(" SUB                dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .MUL;                print(" MUL                dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .DIV;                print(" DIV                dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .MOD;                print(" MOD                dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .CALL;
                    arguments_count := instruction.imm & 0xFFFF;
                    first_argument_register := instruction.imm >> 16;
                                          print(" CALL               dest: R%, callee: R%, this: R%, arguments: R%..R%", instruction.dest, instruction.arg1, instruction.arg2, first_argument_register, first_argument_register + arguments_count - 1);
                case .NEW_CALL;
                    arguments_count := instruction.imm & 0xFFFF;
                    first_argument_register := instruction.imm >> 16;
                                          print(" NEW_CALL            dest: R%, callee: R%, this: R%, arguments: R%..R%", instruction.dest, instruction.arg1, instruction.arg2, first_argument_register, first_argument_register + arguments_count - 1);
                case .RETURN;             print(" RETURN             arg1: R%", instruction.arg1);
                case .NEW_OBJECT;         print(" NEW_OBJECT         dest: R%", instruction.dest);
                case .SET_FIELD;          print(" SET_FIELD          dest: R%, arg1: R%, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.imm, program.property_names[instruction.imm]);
                case .GET_FIELD;          print(" GET_FIELD          dest: R%, arg1: R%, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.imm, program.property_names[instruction.imm]);
                case .NEW_ARRAY;          print(" NEW_ARRAY          dest: R%, imm: % (elements)", instruction.dest, instruction.imm);
                case .ARRAY_GET;          print(" ARRAY_GET          dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .ARRAY_SET;          print(" ARRAY_SET          arg1: R%, arg2: R%, imm: % (index)", instruction.arg1, instruction.arg2, instruction.imm);
                case .LOAD_FUNC;          print(" LOAD_FUNC          dest: R%, imm: % (name: %)", instruction.dest, instruction.imm, program.functions[instruction.imm].name);
                case .EQUAL;              print(" EQUAL              dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .NOT_EQUAL;          print(" NOT_EQUAL          dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .LESS_THAN;          print(" LESS_THAN          dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .GREATER_THAN;       print(" GREATER_THAN       dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .LESS_THAN_EQUAL;    print(" LESS_THAN_EQUAL    dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .GREATER_THAN_EQUAL; print(" GREATER_THAN_EQUAL dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .STRICT_EQUAL;       print(" STRICT_EQUAL       dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .STRICT_NOT_EQUAL;   print(" STRICT_NOT_EQUAL   dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .INSTANCEOF;         print(" INSTANCEOF         dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .IN;                 print(" IN                 dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .BITWISE_AND;        print(" BITWISE_AND        dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .BITWISE_OR;         print(" BITWISE_OR         dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .BITWISE_XOR;        print(" BITWISE_XOR        dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .LEFT_SHIFT;           print(" LEFT_SHIFT           dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .RIGHT_SHIFT;          print(" RIGHT_SHIFT          dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .UNSIGNED_RIGHT_SHIFT; print(" UNSIGNED_RIGHT_SHIFT dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .JUMP;               print(" JUMP               imm: %", instruction.imm);
                case .JUMP_IF_FALSE;      print(" JUMP_IF_FALSE      arg1: R%, imm: %", instruction.arg1, instruction.imm);
                case .JUMP_IF_TRUE;       print(" JUMP_IF_TRUE       arg1: R%, imm: %", instruction.arg1, instruction.imm);
                case .MOVE;               print(" MOVE               dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .LOGICAL_NOT;        print(" LOGICAL_NOT        dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .TYPEOF;             print(" TYPEOF             dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .THROW;              print(" THROW              arg1: R%", instruction.arg1);
                case .YIELD;              print(" YIELD              dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .AWAIT;              print(" AWAIT              dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .IMPORT;             print(" IMPORT             dest: R%, imm: % (source: %)", instruction.dest, instruction.imm, program.constants[instruction.imm]);
                case .EXPORT;             print(" EXPORT             arg1: R%, imm: % (name: %)", instruction.arg1, instruction.imm, ifx instruction.imm == -1 then "default" else program.property_names[instruction.imm]);
                case .LOAD_UPVALUE;       print(" LOAD_UPVALUE       dest: R%, imm: %", instruction.dest, instruction.imm);
                case .STORE_UPVALUE;      print(" STORE_UPVALUE      arg1: R%, imm: %", instruction.arg1, instruction.imm);
                case .LOAD_THIS;          print(" LOAD_THIS          dest: R%", instruction.dest);
                case .TRY_CONTEXT;        print(" TRY_CONTEXT        arg1: R% (catch_reg), imm: % (catch_pc)", instruction.arg1, instruction.imm);
                case .POP_TRY_CONTEXT;    print(" POP_TRY_CONTEXT");
                case .ITERATOR_NEXT;      print(" ITERATOR_NEXT      dest: R%, arg1: R%, imm: % (jump_target)", instruction.dest, instruction.arg1, instruction.imm);
                case .ITERATOR_CLOSE;     print(" ITERATOR_CLOSE     arg1: R%", instruction.arg1);
                case .GET_KEYS;           print(" GET_KEYS           dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .COMPUTED_SET;       print(" COMPUTED_SET       dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .COMPUTED_SET_GETTER;print(" COMPUTED_SET_GETTER dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .COMPUTED_SET_SETTER;print(" COMPUTED_SET_SETTER dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .COMPUTED_SET_METHOD;       print(" COMPUTED_SET_METHOD       dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .COMPUTED_SET_METHOD_GETTER;print(" COMPUTED_SET_METHOD_GETTER dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .COMPUTED_SET_METHOD_SETTER;print(" COMPUTED_SET_METHOD_SETTER dest: R% (obj), arg1: R% (prop), arg2: R% (val)", instruction.dest, instruction.arg1, instruction.arg2);
                case .EXPONENTIATION;     print(" EXPONENTIATION     dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .JUMP_IF_NOT_NULLISH; print(" JUMP_IF_NOT_NULLISH arg1: R%, imm: %", instruction.arg1, instruction.imm);
                case .UNARY_MINUS;        print(" UNARY_MINUS        dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .UNARY_PLUS;         print(" UNARY_PLUS         dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .TO_STRING;          print(" TO_STRING          dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .ADD_CONST;          print(" ADD_CONST          dest: R%, arg1: R%, imm: % (value: %)", instruction.dest, instruction.arg1, instruction.imm, program.constants[instruction.imm]);
                case .SUB_CONST;          print(" SUB_CONST          dest: R%, arg1: R%, imm: % (value: %)", instruction.dest, instruction.arg1, instruction.imm, program.constants[instruction.imm]);
                case .SET_PROTOTYPE;      print(" SET_PROTOTYPE      dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .GET_PROTOTYPE;      print(" GET_PROTOTYPE      dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .SET_HOME_OBJECT;    print(" SET_HOME_OBJECT    dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .PUSH_WITH;          print(" PUSH_WITH          arg1: R%", instruction.arg1);
                case .POP_WITH;           print(" POP_WITH");
                case .WITH_LOAD;          print(" WITH_LOAD          dest: R%, found: R%, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.imm, program.property_names[instruction.imm]);
                case .WITH_RESOLVE;       print(" WITH_RESOLVE       dest: R%, imm: % (name: %)", instruction.dest, instruction.imm, program.property_names[instruction.imm]);
                case .WITH_STORE;         print(" WITH_STORE         holder: R%, arg1: R%, stored: R%, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.arg2, instruction.imm, program.property_names[instruction.imm]);
                case .TO_PROPERTY_KEY;    print(" TO_PROPERTY_KEY    dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .SUPER_CALL;         print(" SUPER_CALL         dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .ADD_REG_REG;        print(" ADD_REG_REG        dest: R%, arg1: R%, arg2: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .JUMP_IF_LESS_THAN;  print(" JUMP_IF_LESS_THAN  arg1: R%, arg2: R%, imm: %", instruction.arg1, instruction.arg2, instruction.imm);
                case .INC_LOCAL;          print(" INC_LOCAL          imm: R%", instruction.imm);
                case .DEC_LOCAL;          print(" DEC_LOCAL          imm: R%", instruction.imm);
                case .ADD_LOCAL_LOCAL;    print(" ADD_LOCAL_LOCAL    dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .SUB_LOCAL_LOCAL;    print(" SUB_LOCAL_LOCAL    dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .JUMP_IF_LOCAL_LESS_THAN_CONST; print(" JUMP_IF_LOCAL_LESS_THAN_CONST r%, imm: %, %", instruction.arg1, instruction.imm, instruction.dest);
                case .DELETE_PROPERTY;    print(" DELETE_PROPERTY r%[r%] -> r%", instruction.arg1, instruction.arg2, instruction.dest);
                case .DELETE_GLOBAL;      print(" DELETE_GLOBAL global[%] -> r%", instruction.imm, instruction.dest);
                case .ARRAY_SLICE;        print(" ARRAY_SLICE        dest: R%, arg1: R%, imm: % (start)", instruction.dest, instruction.arg1, instruction.imm);
                case .ARRAY_PUSH;         print(" ARRAY_PUSH         arg1: R%, arg2: R%", instruction.arg1, instruction.arg2);
                case .OBJECT_SPREAD;      print(" OBJECT_SPREAD      dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .ARRAY_APPEND;       print(" ARRAY_APPEND       arg1: R%, arg2: R%", instruction.arg1, instruction.arg2);
                case .NEW_CALL_APPLY;     print(" NEW_CALL_APPLY     dest: R%, callee: R%, args_array: R%", instruction.dest, instruction.arg1, instruction.arg2);
                case .CALL_APPLY;         print(" CALL_APPLY         dest: R%, callee: R%, this: R%, args_array: R% (imm)", instruction.dest, instruction.arg1, instruction.arg2, instruction.imm);
                case .DYNAMIC_IMPORT;     print(" DYNAMIC_IMPORT     dest: R%, arg1: R%", instruction.dest, instruction.arg1);
                case .REQUIRE_OBJECT_COERCIBLE; print(" REQUIRE_OBJECT_COERCIBLE arg1: R%", instruction.arg1);
                case .REQUIRE_ITERABLE;         print(" REQUIRE_ITERABLE arg1: R%", instruction.arg1);
                case .NEW_ITERATION_ENV;        print(" NEW_ITERATION_ENV");
                case .POP_ENV;                  print(" POP_ENV");
                case .DIRECT_EVAL;              print(" DIRECT_EVAL        dest: R%, callee: R%, info: %, imm: %", instruction.dest, instruction.arg1, instruction.arg2, instruction.imm);
                case .EVAL_SCOPE_LOAD;          print(" EVAL_SCOPE_LOAD    dest: R%, found: R%, depth: %, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.arg2, instruction.imm, program.property_names[instruction.imm]);
                case .EVAL_SCOPE_STORE;         print(" EVAL_SCOPE_STORE   arg1: R%, stored: R%, imm: % (name: %)", instruction.arg1, instruction.arg2, instruction.imm, program.property_names[instruction.imm]);
                case .EVAL_SCOPE_DEFINE;        print(" EVAL_SCOPE_DEFINE  arg1: R%, imm: % (name: %)", instruction.arg1, instruction.imm, program.property_names[instruction.imm]);
                case .EVAL_SCOPE_DELETE;        print(" EVAL_SCOPE_DELETE  dest: R%, deleted: R%, imm: % (name: %)", instruction.dest, instruction.arg1, instruction.imm, program.property_names[instruction.imm]);
                case .GENERATOR_START;          print(" GENERATOR_START");
                case .LOAD_NEW_TARGET;          print(" LOAD_NEW_TARGET    dest: R%", instruction.dest);
            }

            print("\n");
        }
    }
}

operator == :: (a: Value, b: Value) -> bool {
    if a.type != b.type return false;

    if #complete a.type == {
        case .UNDEFINED;       return true;
        case .NULL;            return true;
        case .NUMBER;          return a.number               == b.number;
        case .OBJECT;          return a.object               == b.object;
        case .ARRAY;           return a.object               == b.object;
        case .FUNCTION;        return a.function.function    == b.function.function;
        case .BOOLEAN;         return a.boolean              == b.boolean;
        case .NATIVE_FUNCTION; return a.native_function      == b.native_function;
        case .STRING;          return a.s                    == b.s;
        case .GENERATOR;       return a.generator_object     == b.generator_object;
        case .SYMBOL;          return a.symbol_object        == b.symbol_object;
        case .BIGINT;          return big_int_equals(a.big_integer, b.big_integer);
        case .EMPTY;           return true;
    }
}

Op_Code :: enum u8 {
    LOAD_CONST;
    LOAD_GLOBAL;
    LOAD_GLOBAL_SAFE;
    STORE_GLOBAL;
    LOAD_LOCAL;
    STORE_LOCAL;
    ADD;
    SUB;
    MUL;
    DIV;
    MOD;
    CALL;
    NEW_CALL;
    RETURN;
    NEW_OBJECT;
    SET_FIELD;
    GET_FIELD;
    NEW_ARRAY;
    ARRAY_GET;
    ARRAY_SET;
    LOAD_FUNC;
    EQUAL;
    NOT_EQUAL;
    LESS_THAN;
    GREATER_THAN;
    LESS_THAN_EQUAL;
    GREATER_THAN_EQUAL;
    STRICT_EQUAL;
    STRICT_NOT_EQUAL;
    INSTANCEOF;
    IN;
    BITWISE_AND;
    BITWISE_OR;
    BITWISE_XOR;
    LEFT_SHIFT;
    RIGHT_SHIFT;
    UNSIGNED_RIGHT_SHIFT;
    JUMP;
    JUMP_IF_FALSE;
    JUMP_IF_TRUE;
    MOVE;
    LOGICAL_NOT;
    TYPEOF;
    THROW;
    YIELD;
    AWAIT;
    IMPORT;
    DYNAMIC_IMPORT;
    EXPORT;
    LOAD_UPVALUE;
    STORE_UPVALUE;
    LOAD_THIS;
    TRY_CONTEXT;
    POP_TRY_CONTEXT;
    ITERATOR_NEXT;
    ITERATOR_CLOSE;
    GET_KEYS;
    COMPUTED_SET;
    EXPONENTIATION;
    JUMP_IF_NOT_NULLISH;
    UNARY_MINUS;
    ARRAY_APPEND;
    OBJECT_SPREAD;
    ARRAY_PUSH;
    CALL_APPLY;
    NEW_CALL_APPLY;
    ARRAY_SLICE;
    SET_PROTOTYPE;
    GET_PROTOTYPE;
    SET_HOME_OBJECT;
    PUSH_WITH;
    POP_WITH;
    WITH_LOAD;
    WITH_RESOLVE;
    WITH_STORE;
    TO_PROPERTY_KEY;
    SUPER_CALL;
    ADD_CONST;
    SUB_CONST;
    ADD_REG_REG;
    ADD_LOCAL_LOCAL;
    SUB_LOCAL_LOCAL;
    JUMP_IF_LESS_THAN;
    INC_LOCAL;
    DEC_LOCAL;
    JUMP_IF_LOCAL_LESS_THAN_CONST;
    DELETE_PROPERTY;
    DELETE_GLOBAL;
    UNARY_PLUS;
    TO_STRING;
    COMPUTED_SET_GETTER;
    COMPUTED_SET_SETTER;
    COMPUTED_SET_METHOD;
    COMPUTED_SET_METHOD_GETTER;
    COMPUTED_SET_METHOD_SETTER;
    NEW_ITERATION_ENV;
    POP_ENV;
    REQUIRE_OBJECT_COERCIBLE;
    REQUIRE_ITERABLE;
    DIRECT_EVAL;
    EVAL_SCOPE_LOAD;
    EVAL_SCOPE_STORE;
    EVAL_SCOPE_DEFINE;
    EVAL_SCOPE_DELETE;
    GENERATOR_START;
    LOAD_NEW_TARGET;
}

Instruction :: struct {
    op_code: Op_Code;

    dest:    u16;

    arg1:    u16;
    arg2:    u16;

    imm:     s32;

    line:    u32;

    inline_cache: Inline_Cache;
}

Inline_Cache :: struct {
    shapes:        [PIC_SIZE] *Shape;
    target_shapes: [PIC_SIZE] *Shape;

    offsets: [PIC_SIZE] s32;

    count: s8;
}

Bytecode_Function_Flags :: enum_flags u16 {
    GENERATOR;
    ASYNC;
    TOP_LEVEL;
    ARROW;
    REST_PARAMETER;
    USES_ARGUMENTS;
    IS_STRICT;
    NON_SIMPLE_PARAMS;
    EVAL_CODE;
    HAS_GENERATOR_PARAM_INIT;
}

Bytecode_Function :: struct {
    name: string;

    locals_count:    int;
    arguments_count: int;
    arguments_register: u16;

    instructions: [..] Instruction;
    flags: Bytecode_Function_Flags;

    locals: [..] string;
}

Deferred_Function :: struct {
    bytecode_function: *Bytecode_Function;
    node: *Ast_Node;
    generator: *Bytecode_Generator;
}

Direct_Eval_Info :: struct {
    is_in_parameter_initializer: bool;
    is_strict:                   bool;
    is_top_level:                bool;
    is_arrow:                    bool;
    allow_new_target:            bool;
    allow_super_property:        bool;
    allow_super_call:            bool;
    with_depth:                  int;
    var_env_level:               u16;
    parameter_names:             [..] string;
    lexical_names:               [..] string;
    local_names:                 [..] string;
    local_registers:             [..] u16;
    local_levels:                [..] u16;
}

Bytecode_Program :: struct {
    functions:        [..] *Bytecode_Function;
    constants:        [..] Value;
    globals:            [..] string;
    declared_globals:   [..] bool;
    lexical_globals:    [..] bool;
    script_var_globals: [..] bool;

    property_names:      [..] string;
    property_names_hash: Table(string, int);

    has_error:     bool;
    error_message: string;

    deferred_functions: [..] Deferred_Function;
    direct_eval_infos:  [..] Direct_Eval_Info;
}


Lexical_Scope :: struct {
    parent: *Lexical_Scope;
    variables: [..] string;
    indices:   [..] int;
    is_const:  [..] bool;
}

Bytecode_Generator :: struct {

    program:          *Bytecode_Program;
    current_function: *Bytecode_Function;
    parent:           *Bytecode_Generator;


    current_line:     u32;

    current_scope:    *Lexical_Scope;
    function_scope:   *Lexical_Scope;
    captured_scope:   *Lexical_Scope;

    next_register: u16;

    locals:     [..] string;
    loop_stack: [..] Loop_Context;

    has_error:     bool;
    error_message: string;

    try_depth:     int;
    with_depth:    int;
    pending_label: string;
    is_strict:     bool;

    in_direct_eval_scope:         bool;
    in_parameter_initializer:     bool;
    is_direct_eval_function_code: bool;
    direct_eval_var_env_level:    u16;
    parameter_names:              [..] string;
    completion_register:          s32 = -1;
    tdz_registers:                [..] int;
    allow_new_target:             bool;
    allow_super_property:         bool;
    allow_super_call:             bool;
}

Value_Type :: enum u8 {
    UNDEFINED;
    NULL;
    NUMBER;
    OBJECT;
    ARRAY;
    FUNCTION;
    BOOLEAN;
    NATIVE_FUNCTION;
    STRING;
    GENERATOR;
    SYMBOL;
    BIGINT;
    EMPTY;
}

Function :: struct {
    function:    *Bytecode_Function;
    environment: *Environment;
}

Native_Function :: #type (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value;

Value :: struct {
    object: *Gc_Object;

    union type: Value_Type {
        .NUMBER          ,, number:           float64;
        .BOOLEAN         ,, boolean:          bool;
        .STRING          ,, s:                string;
        .FUNCTION        ,, function:         Function;
        .GENERATOR       ,, generator_object: *Gc_Object;
        .NATIVE_FUNCTION ,, native_function:  Native_Function;
        .SYMBOL          ,, symbol_object:    *Gc_Object;
        .BIGINT          ,, big_integer:      *Gc_Big_Int;
    }
}

Loop_Context :: struct {
    continue_target: int = -1;

    continue_jumps:  [..] int;
    break_jumps:     [..] int;

    is_switch:       bool;
    try_depth:       int;
    label:           string;
}

Variable_Location_Type :: enum { LOCAL; UPVALUE; GLOBAL; NOT_FOUND; }

Variable_Location :: struct {
    type: Variable_Location_Type;
    index: int;
    level: int;
    is_const: bool;
}

PIC_SIZE :: 4;

#scope_module

generate_module_bytecode :: (ast: *Ast_Program, program: *Bytecode_Program, name: string, is_strict := false, track_completion := false) -> *Bytecode_Function {
    generator: Bytecode_Generator;
    generator.function_scope = New(Lexical_Scope,, temp);
    generator.function_scope.variables.allocator = temp;
    generator.function_scope.indices.allocator = temp;
    generator.function_scope.is_const.allocator = temp;
    generator.current_scope = generator.function_scope;
    generator.program          = program;
    generator.locals.allocator = temp;
    generator.loop_stack.allocator = temp;
    generator.tdz_registers.allocator = temp;

    module_function := New(Bytecode_Function);

    module_function.name = copy_string(name);
    module_function.flags |= .TOP_LEVEL;

    array_add(*generator.program.functions, module_function);

    generator.current_function = module_function;

    if is_strict || has_strict_directive(ast.statements) {
        generator.is_strict = true;
        module_function.flags |= .IS_STRICT;
    }

    if track_completion {
        module_function.flags |= .EVAL_CODE;
        if generator.is_strict {
            module_function.flags &= ~.TOP_LEVEL;
        }
        completion_register := allocate_register(*generator, -1);
        generator.completion_register = cast(s32) completion_register;
        load_const(*generator, completion_register, .{ type = .UNDEFINED });
        predeclare_lexical_bindings(*generator, ast.statements);
        if !generator.is_strict {
            for ast.statements collect_globals(*generator, it, is_top_level = false);
        }
    } else {
        for ast.statements collect_globals(*generator, it);
    }
    for ast.statements if it && it.kind == .FUNCTION_DECLARATION emit_statement(*generator, it);
    for ast.statements if it && it.kind != .FUNCTION_DECLARATION emit_statement(*generator, it);

    if track_completion {
        emit_instruction(*generator, .{ op_code = .RETURN, arg1 = cast(u16) generator.completion_register });
    }

    module_function.locals_count = max(module_function.locals_count, generator.next_register);

    compile_deferred_functions(*generator);

    if generator.has_error {
        generator.program.has_error = true;
        generator.program.error_message = generator.error_message;
        array_ordered_remove_by_value(*generator.program.functions, module_function);
        return null;
    }

    return module_function;
}

generate_eval_bytecode :: (ast: *Ast_Program, program: *Bytecode_Program, info: *Direct_Eval_Info, is_strict: bool) -> *Bytecode_Function {
    caller_generators: [] Bytecode_Generator;
    caller_scopes: [] *Lexical_Scope;
    has_caller_locals := !info.is_top_level || info.local_names.count > 0;
    if has_caller_locals {
        max_level := 0;
        for local_level: info.local_levels {
            if cast(int) local_level > max_level max_level = cast(int) local_level;
        }
        caller_generators = NewArray(max_level + 1, Bytecode_Generator,, temp);
        caller_scopes = NewArray(max_level + 1, *Lexical_Scope,, temp);
        for level_index: 0..max_level {
            caller_scopes[level_index] = New(Lexical_Scope,, temp);
            caller_scopes[level_index].variables.allocator = temp;
            caller_scopes[level_index].indices.allocator = temp;
            caller_scopes[level_index].is_const.allocator = temp;

            caller_generators[level_index].current_scope = caller_scopes[level_index];
            caller_generators[level_index].function_scope = caller_scopes[level_index];
            caller_generators[level_index].program = program;
            caller_generators[level_index].locals.allocator = temp;
            caller_generators[level_index].loop_stack.allocator = temp;
        }
        for level_index: 0..max_level - 1 {
            caller_generators[level_index].parent = *caller_generators[level_index + 1];
            caller_generators[level_index].captured_scope = caller_scopes[level_index + 1];
        }
        for local_name, local_index: info.local_names {
            target_level := cast(int) info.local_levels[local_index];
            array_add(*caller_scopes[target_level].variables, local_name);
            array_add(*caller_scopes[target_level].indices, cast(int) info.local_registers[local_index]);
            array_add(*caller_scopes[target_level].is_const, false);
        }
    }

    eval_function_scope := New(Lexical_Scope,, temp);
    eval_function_scope.variables.allocator = temp;
    eval_function_scope.indices.allocator = temp;
    eval_function_scope.is_const.allocator = temp;

    eval_generator: Bytecode_Generator;
    eval_generator.current_scope = eval_function_scope;
    eval_generator.function_scope = eval_function_scope;
    eval_generator.captured_scope = ifx has_caller_locals then caller_scopes[0] else null;
    eval_generator.parent = ifx has_caller_locals then *caller_generators[0] else null;
    eval_generator.program = program;
    eval_generator.locals.allocator = temp;
    eval_generator.loop_stack.allocator = temp;
    eval_generator.tdz_registers.allocator = temp;
    eval_generator.is_strict = is_strict;
    eval_generator.with_depth = info.with_depth;
    eval_generator.direct_eval_var_env_level = info.var_env_level;
    eval_generator.in_direct_eval_scope = !info.is_top_level;
    eval_generator.is_direct_eval_function_code = !is_strict && !info.is_top_level;
    eval_generator.allow_new_target = info.allow_new_target;
    eval_generator.allow_super_property = info.allow_super_property;
    eval_generator.allow_super_call = info.allow_super_call;

    eval_function := New(Bytecode_Function);
    eval_function.name = copy_string("eval");
    eval_function.flags |= .EVAL_CODE;
    if is_strict eval_function.flags |= .IS_STRICT;
    if !is_strict && info.is_top_level eval_function.flags |= .TOP_LEVEL;

    array_add(*eval_generator.program.functions, eval_function);
    eval_generator.current_function = eval_function;

    completion_register := allocate_register(*eval_generator, -1);
    eval_generator.completion_register = cast(s32) completion_register;
    load_const(*eval_generator, completion_register, .{ type = .UNDEFINED });
    predeclare_lexical_bindings(*eval_generator, ast.statements);

    if !is_strict && info.is_top_level {
        for ast.statements collect_globals(*eval_generator, it, is_top_level = false);
    }

    for ast.statements if it && it.kind == .FUNCTION_DECLARATION emit_statement(*eval_generator, it);
    for ast.statements if it && it.kind != .FUNCTION_DECLARATION emit_statement(*eval_generator, it);

    emit_instruction(*eval_generator, .{ op_code = .RETURN, arg1 = cast(u16) eval_generator.completion_register });

    eval_function.locals_count = max(eval_function.locals_count, eval_generator.next_register);

    compile_deferred_functions(*eval_generator);

    if eval_generator.has_error {
        eval_generator.program.has_error = true;
        eval_generator.program.error_message = eval_generator.error_message;
        array_ordered_remove_by_value(*eval_generator.program.functions, eval_function);
        return null;
    }

    return eval_function;
}

collect_var_declared_names :: (statements: [] *Ast_Node, names: *[..] string) {
    for statement: statements {
        collect_var_declared_names_from_node(statement, names, true);
    }
}

add_global :: (generator: *Bytecode_Generator, name: string, is_declared := false, is_lexical := false, is_script_var := false) -> int {
    for global: generator.program.globals if global == name {
        if is_declared && it_index < generator.program.declared_globals.count {
            generator.program.declared_globals[it_index] = true;
        }
        if is_lexical && it_index < generator.program.lexical_globals.count {
            generator.program.lexical_globals[it_index] = true;
        }
        if is_script_var && it_index < generator.program.script_var_globals.count {
            generator.program.script_var_globals[it_index] = true;
        }
        return it_index;
    }

    index := generator.program.globals.count;
    array_add(*generator.program.globals, copy_string(name,, context.default_allocator));
    array_add(*generator.program.declared_globals, is_declared);
    array_add(*generator.program.lexical_globals, is_lexical);
    array_add(*generator.program.script_var_globals, is_script_var);
    return index;
}

#scope_file

predeclare_lexical_bindings :: (generator: *Bytecode_Generator, statements: [] *Ast_Node) {
    generator.tdz_registers.allocator = temp;
    for statement: statements {
        if !statement continue;

        if statement.kind == .VARIABLE_DECLARATION {
            variable_declaration := cast(*Ast_Variable_Declaration) statement;
            if variable_declaration.declaration_type == "let" || variable_declaration.declaration_type == "const" {
                is_const := variable_declaration.declaration_type == "const";
                identifiers: [..] string;
                identifiers.allocator = temp;
                for declarator: variable_declaration.declarations {
                    collect_identifiers(declarator.identifier, *identifiers);
                }
                for name: identifiers {
                    already_declared := false;
                    for existing_name: generator.current_scope.variables {
                        if existing_name == name {
                            already_declared = true;
                            break;
                        }
                    }
                    if already_declared continue;

                    register := allocate_register(generator, -1);
                    while generator.locals.count <= register array_add(*generator.locals, "");
                    generator.locals[register] = name;

                    array_add(*generator.current_scope.variables, name);
                    array_add(*generator.current_scope.indices, cast(int) register);
                    array_add(*generator.current_scope.is_const, is_const);
                    array_add(*generator.tdz_registers, cast(int) register);
                    load_const(generator, register, .{ type = .EMPTY });
                }
            }
        } else if statement.kind == .CLASS_DECLARATION {
            class_declaration := cast(*Ast_Class_Declaration) statement;
            if class_declaration.identifier && class_declaration.identifier.kind == .IDENTIFIER {
                name := (cast(*Ast_Identifier) class_declaration.identifier).name;
                already_declared := false;
                for existing_name: generator.current_scope.variables {
                    if existing_name == name {
                        already_declared = true;
                        break;
                    }
                }
                if !already_declared {
                    register := allocate_register(generator, -1);
                    while generator.locals.count <= register array_add(*generator.locals, "");
                    generator.locals[register] = name;

                    array_add(*generator.current_scope.variables, name);
                    array_add(*generator.current_scope.indices, cast(int) register);
                    array_add(*generator.current_scope.is_const, false);
                    array_add(*generator.tdz_registers, cast(int) register);
                    load_const(generator, register, .{ type = .EMPTY });
                }
            }
        }
    }
}

compile_deferred_functions :: (generator: *Bytecode_Generator) {
    while generator.program.deferred_functions.count > 0 {
        deferred_function := pop(*generator.program.deferred_functions);
        if deferred_function.node.kind == .FUNCTION_EXPRESSION {
            function_expression := cast(*Ast_Function_Expression) deferred_function.node;
            has_parameter_expressions := parameters_have_expressions(function_expression.parameters);
            deferred_function.generator.in_parameter_initializer = has_parameter_expressions;
            for parameter, parameter_index: function_expression.parameters {
                if !parameter continue;
                if parameter.kind == .ASSIGNMENT_EXPRESSION || parameter.kind == .ARRAY_LITERAL || parameter.kind == .OBJECT_LITERAL {
                    emit_store(deferred_function.generator, parameter, cast(u16) parameter_index);
                } else if parameter.kind == .SPREAD_ELEMENT {
                    spread := cast(*Ast_Spread_Element) parameter;
                    if spread.argument && spread.argument.kind != .IDENTIFIER {
                        emit_store(deferred_function.generator, spread.argument, cast(u16) parameter_index);
                    }
                }
            }
            deferred_function.generator.in_parameter_initializer = false;
            if has_parameter_expressions {
                if (deferred_function.bytecode_function.flags & .GENERATOR) != 0 {
                    deferred_function.bytecode_function.flags |= .HAS_GENERATOR_PARAM_INIT;
                    emit_instruction(deferred_function.generator, .{ op_code = .GENERATOR_START });
                }
                body_scope := New(Lexical_Scope,, temp);
                body_scope.variables.allocator = temp;
                body_scope.indices.allocator = temp;
                body_scope.is_const.allocator = temp;
                body_scope.parent = deferred_function.generator.function_scope;
                deferred_function.generator.current_scope = body_scope;
                deferred_function.generator.function_scope = body_scope;
            }
            for function_expression.body.body if it && it.kind == .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
            for function_expression.body.body if it && it.kind != .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
            deferred_function.bytecode_function.locals_count = max(deferred_function.bytecode_function.locals_count, deferred_function.generator.next_register);
            for deferred_function.generator.locals array_add(*deferred_function.bytecode_function.locals, it);
        } else if deferred_function.node.kind == .ARROW_FUNCTION_EXPRESSION {
            arrow_expression := cast(*Ast_Arrow_Function_Expression) deferred_function.node;
            has_parameter_expressions := parameters_have_expressions(arrow_expression.parameters);
            deferred_function.generator.in_parameter_initializer = has_parameter_expressions;
            for parameter, parameter_index: arrow_expression.parameters {
                if !parameter continue;
                if parameter.kind == .ASSIGNMENT_EXPRESSION || parameter.kind == .ARRAY_LITERAL || parameter.kind == .OBJECT_LITERAL {
                    emit_store(deferred_function.generator, parameter, cast(u16) parameter_index);
                } else if parameter.kind == .SPREAD_ELEMENT {
                    spread := cast(*Ast_Spread_Element) parameter;
                    if spread.argument && spread.argument.kind != .IDENTIFIER {
                        emit_store(deferred_function.generator, spread.argument, cast(u16) parameter_index);
                    }
                }
            }
            deferred_function.generator.in_parameter_initializer = false;
            if has_parameter_expressions {
                body_scope := New(Lexical_Scope,, temp);
                body_scope.variables.allocator = temp;
                body_scope.indices.allocator = temp;
                body_scope.is_const.allocator = temp;
                body_scope.parent = deferred_function.generator.function_scope;
                deferred_function.generator.current_scope = body_scope;
                deferred_function.generator.function_scope = body_scope;
            }
            if arrow_expression.body.kind == .BLOCK_STATEMENT {
                block_statement := cast(*Ast_Block_Statement) arrow_expression.body;
                for block_statement.body if it && it.kind == .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
                for block_statement.body if it && it.kind != .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
            } else {
                register := emit_expression(deferred_function.generator, arrow_expression.body, true);
                instruction := Instruction.{ op_code = .RETURN, arg1 = register };
                emit_instruction(deferred_function.generator, instruction);
            }
            deferred_function.bytecode_function.locals_count = max(deferred_function.bytecode_function.locals_count, deferred_function.generator.next_register);
            for deferred_function.generator.locals array_add(*deferred_function.bytecode_function.locals, it);
        } else if deferred_function.node.kind == .FUNCTION_DECLARATION {
            function_declaration := cast(*Ast_Function_Declaration) deferred_function.node;
            has_parameter_expressions := parameters_have_expressions(function_declaration.parameters);
            deferred_function.generator.in_parameter_initializer = has_parameter_expressions;
            for parameter, parameter_index: function_declaration.parameters {
                if !parameter continue;
                if parameter.kind == .ASSIGNMENT_EXPRESSION || parameter.kind == .ARRAY_LITERAL || parameter.kind == .OBJECT_LITERAL {
                    emit_store(deferred_function.generator, parameter, cast(u16) parameter_index);
                } else if parameter.kind == .SPREAD_ELEMENT {
                    spread := cast(*Ast_Spread_Element) parameter;
                    if spread.argument && spread.argument.kind != .IDENTIFIER {
                        emit_store(deferred_function.generator, spread.argument, cast(u16) parameter_index);
                    }
                }
            }
            deferred_function.generator.in_parameter_initializer = false;
            if has_parameter_expressions {
                if (deferred_function.bytecode_function.flags & .GENERATOR) != 0 {
                    deferred_function.bytecode_function.flags |= .HAS_GENERATOR_PARAM_INIT;
                    emit_instruction(deferred_function.generator, .{ op_code = .GENERATOR_START });
                }
                body_scope := New(Lexical_Scope,, temp);
                body_scope.variables.allocator = temp;
                body_scope.indices.allocator = temp;
                body_scope.is_const.allocator = temp;
                body_scope.parent = deferred_function.generator.function_scope;
                deferred_function.generator.current_scope = body_scope;
                deferred_function.generator.function_scope = body_scope;
            }
            for function_declaration.body.body if it && it.kind == .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
            for function_declaration.body.body if it && it.kind != .FUNCTION_DECLARATION emit_statement(deferred_function.generator, it);
            deferred_function.bytecode_function.locals_count = max(deferred_function.bytecode_function.locals_count, deferred_function.generator.next_register);
            for deferred_function.generator.locals array_add(*deferred_function.bytecode_function.locals, it);
        }

        if deferred_function.generator.has_error {
            generator.has_error = true;
            generator.error_message = deferred_function.generator.error_message;
        }
    }
}

collect_var_declared_names_from_node :: (node: *Ast_Node, names: *[..] string, is_top_level: bool) {
    if !node return;

    if node.kind == {
        case .VARIABLE_DECLARATION;
            variable_declaration := cast(*Ast_Variable_Declaration) node;
            if variable_declaration.declaration_type == "var" {
                for declarator: variable_declaration.declarations {
                    collect_identifiers(declarator.identifier, names);
                }
            }

        case .FUNCTION_DECLARATION;
            if is_top_level {
                function_declaration := cast(*Ast_Function_Declaration) node;
                if function_declaration.identifier {
                    array_add(names, function_declaration.identifier.name);
                }
            }

        case .BLOCK_STATEMENT;
            block_statement := cast(*Ast_Block_Statement) node;
            for statement: block_statement.body {
                collect_var_declared_names_from_node(statement, names, false);
            }

        case .IF_STATEMENT;
            if_statement := cast(*Ast_If_Statement) node;
            collect_var_declared_names_from_node(if_statement.then_branch, names, false);
            collect_var_declared_names_from_node(if_statement.else_branch, names, false);

        case .WHILE_STATEMENT;
            while_statement := cast(*Ast_While_Statement) node;
            collect_var_declared_names_from_node(while_statement.body, names, false);

        case .DO_WHILE_STATEMENT;
            do_while_statement := cast(*Ast_Do_While_Statement) node;
            collect_var_declared_names_from_node(do_while_statement.body, names, false);

        case .FOR_STATEMENT;
            for_statement := cast(*Ast_For_Statement) node;
            collect_var_declared_names_from_node(for_statement.init, names, false);
            collect_var_declared_names_from_node(for_statement.body, names, false);

        case .FOR_IN_STATEMENT;
            for_in_statement := cast(*Ast_For_In_Statement) node;
            collect_var_declared_names_from_node(for_in_statement.left, names, false);
            collect_var_declared_names_from_node(for_in_statement.body, names, false);

        case .FOR_OF_STATEMENT;
            for_of_statement := cast(*Ast_For_Of_Statement) node;
            collect_var_declared_names_from_node(for_of_statement.left, names, false);
            collect_var_declared_names_from_node(for_of_statement.body, names, false);

        case .WITH_STATEMENT;
            with_statement := cast(*Ast_With_Statement) node;
            collect_var_declared_names_from_node(with_statement.body, names, false);

        case .SWITCH_STATEMENT;
            switch_statement := cast(*Ast_Switch_Statement) node;
            for case_clause: switch_statement.cases {
                for statement: case_clause.consequent {
                    collect_var_declared_names_from_node(statement, names, false);
                }
            }

        case .TRY_STATEMENT;
            try_statement := cast(*Ast_Try_Statement) node;
            collect_var_declared_names_from_node(cast(*Ast_Node) try_statement.try_block, names, false);
            if try_statement.catch_block collect_var_declared_names_from_node(cast(*Ast_Node) try_statement.catch_block, names, false);
            if try_statement.finally_block collect_var_declared_names_from_node(cast(*Ast_Node) try_statement.finally_block, names, false);

        case .LABELED_STATEMENT;
            labeled_statement := cast(*Ast_Labeled_Statement) node;
            collect_var_declared_names_from_node(labeled_statement.body, names, false);
    }
}

pattern_has_default :: (node: *Ast_Node) -> bool {
    if !node return false;

    if node.kind == {
        case .ASSIGNMENT_EXPRESSION;
            return true;
        case .ARRAY_LITERAL;
            array_literal := cast(*Ast_Array_Literal) node;
            for element: array_literal.elements {
                if pattern_has_default(element) return true;
            }
        case .OBJECT_LITERAL;
            object_literal := cast(*Ast_Object_Literal) node;
            for property: object_literal.properties {
                if pattern_has_default(property.value) return true;
            }
        case .SPREAD_ELEMENT;
            spread_element := cast(*Ast_Spread_Element) node;
            return pattern_has_default(spread_element.argument);
    }

    return false;
}

parameters_have_expressions :: (parameters: [] *Ast_Node) -> bool {
    for parameter: parameters {
        if pattern_has_default(parameter) return true;
    }
    return false;
}

parameters_contain_direct_eval :: (parameters: [] *Ast_Node) -> bool {
    for parameter: parameters {
        if node_contains_direct_eval(parameter) return true;
    }
    return false;
}

node_contains_direct_eval :: (node: *Ast_Node) -> bool {
    if !node return false;

    if node.kind == {
        case .CALL_EXPRESSION;
            call_expression := cast(*Ast_Call_Expression) node;
            if call_expression.callee && call_expression.callee.kind == .IDENTIFIER {
                identifier := cast(*Ast_Identifier) call_expression.callee;
                if identifier.name == "eval" && !identifier.is_sequence_expression return true;
            }
            if node_contains_direct_eval(call_expression.callee) return true;
            for argument: call_expression.arguments {
                if node_contains_direct_eval(argument) return true;
            }

        case .PROGRAM;
            program := cast(*Ast_Program) node;
            for statement: program.statements {
                if node_contains_direct_eval(statement) return true;
            }

        case .BLOCK_STATEMENT;
            block_statement := cast(*Ast_Block_Statement) node;
            for statement: block_statement.body {
                if node_contains_direct_eval(statement) return true;
            }

        case .EXPRESSION_STATEMENT;
            expression_statement := cast(*Ast_Expression_Statement) node;
            return node_contains_direct_eval(expression_statement.expression);

        case .VARIABLE_DECLARATION;
            variable_declaration := cast(*Ast_Variable_Declaration) node;
            for declarator: variable_declaration.declarations {
                if node_contains_direct_eval(declarator.identifier) return true;
                if node_contains_direct_eval(declarator.init) return true;
            }

        case .ASSIGNMENT_EXPRESSION;
            assignment_expression := cast(*Ast_Assignment_Expression) node;
            return node_contains_direct_eval(assignment_expression.left) || node_contains_direct_eval(assignment_expression.right);

        case .BINARY_EXPRESSION;
            binary_expression := cast(*Ast_Binary_Expression) node;
            return node_contains_direct_eval(binary_expression.left) || node_contains_direct_eval(binary_expression.right);

        case .LOGICAL_EXPRESSION;
            logical_expression := cast(*Ast_Logical_Expression) node;
            return node_contains_direct_eval(logical_expression.left) || node_contains_direct_eval(logical_expression.right);

        case .CONDITIONAL_EXPRESSION;
            conditional_expression := cast(*Ast_Conditional_Expression) node;
            return node_contains_direct_eval(conditional_expression.test) || node_contains_direct_eval(conditional_expression.consequent) || node_contains_direct_eval(conditional_expression.alternate);

        case .UNARY_EXPRESSION;
            unary_expression := cast(*Ast_Unary_Expression) node;
            return node_contains_direct_eval(unary_expression.right);

        case .UPDATE_EXPRESSION;
            update_expression := cast(*Ast_Update_Expression) node;
            return node_contains_direct_eval(update_expression.argument);

        case .YIELD_EXPRESSION; #through;
        case .AWAIT_EXPRESSION;
            yield_expression := cast(*Ast_Yield_Expression) node;
            return node_contains_direct_eval(yield_expression.argument);

        case .NEW_EXPRESSION;
            new_expression := cast(*Ast_New_Expression) node;
            if node_contains_direct_eval(new_expression.callee) return true;
            for argument: new_expression.arguments {
                if node_contains_direct_eval(argument) return true;
            }

        case .MEMBER_EXPRESSION;
            member_expression := cast(*Ast_Member_Expression) node;
            return node_contains_direct_eval(member_expression.object) || (member_expression.computed && node_contains_direct_eval(member_expression.property));

        case .ARRAY_LITERAL;
            array_literal := cast(*Ast_Array_Literal) node;
            for element: array_literal.elements {
                if node_contains_direct_eval(element) return true;
            }

        case .OBJECT_LITERAL;
            object_literal := cast(*Ast_Object_Literal) node;
            for property: object_literal.properties {
                if node_contains_direct_eval(property.key_expression) return true;
                if node_contains_direct_eval(property.value) return true;
            }

        case .SPREAD_ELEMENT;
            spread_element := cast(*Ast_Spread_Element) node;
            return node_contains_direct_eval(spread_element.argument);

        case .TEMPLATE_LITERAL;
            template_literal := cast(*Ast_Template_Literal) node;
            for expression: template_literal.expressions {
                if node_contains_direct_eval(expression) return true;
            }

        case .RETURN_STATEMENT;
            return_statement := cast(*Ast_Return_Statement) node;
            return node_contains_direct_eval(return_statement.argument);

        case .THROW_STATEMENT;
            throw_statement := cast(*Ast_Throw_Statement) node;
            return node_contains_direct_eval(throw_statement.argument);

        case .IF_STATEMENT;
            if_statement := cast(*Ast_If_Statement) node;
            return node_contains_direct_eval(if_statement.condition) || node_contains_direct_eval(if_statement.then_branch) || node_contains_direct_eval(if_statement.else_branch);

        case .WHILE_STATEMENT;
            while_statement := cast(*Ast_While_Statement) node;
            return node_contains_direct_eval(while_statement.condition) || node_contains_direct_eval(while_statement.body);

        case .DO_WHILE_STATEMENT;
            do_while_statement := cast(*Ast_Do_While_Statement) node;
            return node_contains_direct_eval(do_while_statement.body) || node_contains_direct_eval(do_while_statement.condition);

        case .FOR_STATEMENT;
            for_statement := cast(*Ast_For_Statement) node;
            return node_contains_direct_eval(for_statement.init) || node_contains_direct_eval(for_statement.condition) || node_contains_direct_eval(cast(*Ast_Node) for_statement.update) || node_contains_direct_eval(for_statement.body);

        case .FOR_IN_STATEMENT;
            for_in_statement := cast(*Ast_For_In_Statement) node;
            return node_contains_direct_eval(for_in_statement.left) || node_contains_direct_eval(for_in_statement.right) || node_contains_direct_eval(for_in_statement.body);

        case .FOR_OF_STATEMENT;
            for_of_statement := cast(*Ast_For_Of_Statement) node;
            return node_contains_direct_eval(for_of_statement.left) || node_contains_direct_eval(for_of_statement.right) || node_contains_direct_eval(for_of_statement.body);

        case .WITH_STATEMENT;
            with_statement := cast(*Ast_With_Statement) node;
            return node_contains_direct_eval(with_statement.object) || node_contains_direct_eval(with_statement.body);

        case .SWITCH_STATEMENT;
            switch_statement := cast(*Ast_Switch_Statement) node;
            if node_contains_direct_eval(switch_statement.discriminant) return true;
            for case_clause: switch_statement.cases {
                if node_contains_direct_eval(case_clause.test) return true;
                for statement: case_clause.consequent {
                    if node_contains_direct_eval(statement) return true;
                }
            }

        case .TRY_STATEMENT;
            try_statement := cast(*Ast_Try_Statement) node;
            if node_contains_direct_eval(cast(*Ast_Node) try_statement.try_block) return true;
            if try_statement.catch_block && node_contains_direct_eval(cast(*Ast_Node) try_statement.catch_block) return true;
            if try_statement.finally_block && node_contains_direct_eval(cast(*Ast_Node) try_statement.finally_block) return true;

        case .LABELED_STATEMENT;
            labeled_statement := cast(*Ast_Labeled_Statement) node;
            return node_contains_direct_eval(labeled_statement.body);

        case .FUNCTION_DECLARATION;
            function_declaration := cast(*Ast_Function_Declaration) node;
            if parameters_contain_direct_eval(function_declaration.parameters) return true;
            return node_contains_direct_eval(cast(*Ast_Node) function_declaration.body);

        case .FUNCTION_EXPRESSION;
            function_expression := cast(*Ast_Function_Expression) node;
            if parameters_contain_direct_eval(function_expression.parameters) return true;
            return node_contains_direct_eval(cast(*Ast_Node) function_expression.body);

        case .ARROW_FUNCTION_EXPRESSION;
            arrow_expression := cast(*Ast_Arrow_Function_Expression) node;
            if parameters_contain_direct_eval(arrow_expression.parameters) return true;
            return node_contains_direct_eval(arrow_expression.body);

        case .CLASS_DECLARATION;
            class_declaration := cast(*Ast_Class_Declaration) node;
            if node_contains_direct_eval(class_declaration.super_class) return true;
            return node_contains_direct_eval(cast(*Ast_Node) class_declaration.body);

        case .CLASS_EXPRESSION;
            class_expression := cast(*Ast_Class_Expression) node;
            if node_contains_direct_eval(class_expression.super_class) return true;
            return node_contains_direct_eval(cast(*Ast_Node) class_expression.body);

        case .CLASS_BODY;
            class_body := cast(*Ast_Class_Body) node;
            for member: class_body.body {
                if node_contains_direct_eval(cast(*Ast_Node) member) return true;
            }

        case .METHOD_DEFINITION;
            method_definition := cast(*Ast_Method_Definition) node;
            if method_definition.computed && node_contains_direct_eval(method_definition.key) return true;
            return node_contains_direct_eval(method_definition.value);

        case .EXPORT_STATEMENT;
            export_statement := cast(*Ast_Export_Statement) node;
            return node_contains_direct_eval(export_statement.declaration);

        case .IMPORT_EXPRESSION;
            import_expression := cast(*Ast_Import_Expression) node;
            return node_contains_direct_eval(import_expression.argument);
    }

    return false;
}

get_property_index :: (generator: *Bytecode_Generator, name: string) -> int {
    return get_property_index_standalone(generator.program, name);
}

emit_instruction :: (generator: *Bytecode_Generator, instruction: Instruction) {
    assert(generator.current_function != null);

    modified_instruction := instruction;
    modified_instruction.line = generator.current_line;
    array_add(*generator.current_function.instructions, modified_instruction);
}

collect_identifiers :: (node: *Ast_Node, identifiers: *[..] string) {
    if !node return;

    if node.kind == {
        case .IDENTIFIER;
            identifier := cast(*Ast_Identifier) node;
            array_add(identifiers, identifier.name);

        case .ARRAY_LITERAL;
            array_literal := cast(*Ast_Array_Literal) node;
            for array_literal.elements collect_identifiers(it, identifiers);

        case .OBJECT_LITERAL;
            object_literal := cast(*Ast_Object_Literal) node;
            for object_literal.properties collect_identifiers(it.value, identifiers);

        case .ASSIGNMENT_EXPRESSION;
            assignment := cast(*Ast_Assignment_Expression) node;
            collect_identifiers(assignment.left, identifiers);

        case .SPREAD_ELEMENT;
            spread := cast(*Ast_Spread_Element) node;
            collect_identifiers(spread.argument, identifiers);
    }
}

collect_globals :: (generator: *Bytecode_Generator, node: *Ast_Node, is_top_level: bool = false) {
    if !node return;

    is_eval := generator.current_function != null && (generator.current_function.flags & .EVAL_CODE) != 0;

    if node.kind == {
        case .VARIABLE_DECLARATION;
            variable_declaration := cast(*Ast_Variable_Declaration) node;

            if variable_declaration.declaration_type == "var" {
                identifiers: [..] string;
                identifiers.allocator = temp;

                for variable_declaration.declarations collect_identifiers(it.identifier, *identifiers);

                for identifiers {
                    add_global(generator, it, is_declared = !is_eval, is_script_var = !is_eval);
                }
            } else if is_top_level && !is_eval {
                identifiers: [..] string;
                identifiers.allocator = temp;

                for variable_declaration.declarations collect_identifiers(it.identifier, *identifiers);

                for identifiers {
                    add_global(generator, it, is_declared = true, is_lexical = true);
                }
            }

            for variable_declaration.declarations if it.init collect_globals(generator, it.init, false);

        case .CLASS_DECLARATION;
            class_declaration := cast(*Ast_Class_Declaration) node;
            if is_top_level && !is_eval && class_declaration.identifier && class_declaration.identifier.kind == .IDENTIFIER {
                identifier := cast(*Ast_Identifier) class_declaration.identifier;
                add_global(generator, identifier.name, is_declared = true, is_lexical = true);
            }

        case .IDENTIFIER;
            identifier := cast(*Ast_Identifier) node;

            is_local := false;
            for generator.locals if it == identifier.name {
                is_local = true;
                break;
            }

            if !is_local {
                add_global(generator, identifier.name, is_declared = false);
            }

        case .PROGRAM;
            program := cast(*Ast_Program) node;
            for program.statements collect_globals(generator, it, is_top_level = true);

        case .BLOCK_STATEMENT;
            block_statement := cast(*Ast_Block_Statement) node;
            for block_statement.body collect_globals(generator, it, is_top_level = false);

        case .FUNCTION_DECLARATION;
            function_declaration := cast(*Ast_Function_Declaration) node;

            if generator.current_function.name == "main" || (generator.current_function.name.count > 0 && generator.current_function.name[0] == "/") {
                add_global(generator, function_declaration.identifier.name, is_declared = !is_eval, is_script_var = !is_eval);
            }

        case .EXPRESSION_STATEMENT;
            expression_statement := cast(*Ast_Expression_Statement) node;
            collect_globals(generator, expression_statement.expression);

        case .ASSIGNMENT_EXPRESSION;
            assignment_expression := cast(*Ast_Assignment_Expression) node;

            collect_globals(generator, assignment_expression.left);
            collect_globals(generator, assignment_expression.right);

        case .BINARY_EXPRESSION;
            binary_expression := cast(*Ast_Binary_Expression) node;

            current_binary := binary_expression;
            while current_binary.left.kind == .BINARY_EXPRESSION {
                collect_globals(generator, current_binary.right);
                current_binary = cast(*Ast_Binary_Expression) current_binary.left;
            }
            collect_globals(generator, current_binary.right);
            collect_globals(generator, current_binary.left);

        case .CALL_EXPRESSION;
            call_expression := cast(*Ast_Call_Expression) node;

            collect_globals(generator, call_expression.callee);

            for call_expression.arguments collect_globals(generator, it);

        case .NEW_EXPRESSION;
            new_expression := cast(*Ast_New_Expression) node;

            collect_globals(generator, new_expression.callee);

            for new_expression.arguments collect_globals(generator, it);

        case .MEMBER_EXPRESSION;
            member_expression := cast(*Ast_Member_Expression) node;
            collect_globals(generator, member_expression.object);

        case .IF_STATEMENT;
            if_statement := cast(*Ast_If_Statement) node;

            collect_globals(generator, if_statement.condition);
            collect_globals(generator, if_statement.then_branch);
            collect_globals(generator, if_statement.else_branch);

        case .WHILE_STATEMENT;
            while_statement := cast(*Ast_While_Statement) node;

            collect_globals(generator, while_statement.condition);
            collect_globals(generator, while_statement.body);

        case .DO_WHILE_STATEMENT;
            do_while_statement := cast(*Ast_Do_While_Statement) node;

            collect_globals(generator, do_while_statement.body);
            collect_globals(generator, do_while_statement.condition);

        case .WITH_STATEMENT;
            with_statement := cast(*Ast_With_Statement) node;

            collect_globals(generator, with_statement.object, false);
            collect_globals(generator, with_statement.body, false);

        case .RETURN_STATEMENT;
            return_statement := cast(*Ast_Return_Statement) node;
            collect_globals(generator, return_statement.argument);

        case .EXPORT_STATEMENT;
            export_statement := cast(*Ast_Export_Statement) node;
            collect_globals(generator, export_statement.declaration);

        case .TRY_STATEMENT;
            try_statement := cast(*Ast_Try_Statement) node;

            collect_globals(generator, cast(*Ast_Node) try_statement.try_block);

            if try_statement.catch_block   collect_globals(generator, cast(*Ast_Node) try_statement.catch_block);
            if try_statement.finally_block collect_globals(generator, cast(*Ast_Node) try_statement.finally_block);

        case .FOR_OF_STATEMENT;
            for_of_statement := cast(*Ast_For_Of_Statement) node;

            collect_globals(generator, for_of_statement.left);
            collect_globals(generator, for_of_statement.right);
            collect_globals(generator, for_of_statement.body);

        case .FOR_IN_STATEMENT;
            for_in_statement := cast(*Ast_For_In_Statement) node;

            collect_globals(generator, for_in_statement.left);
            collect_globals(generator, for_in_statement.right);
            collect_globals(generator, for_in_statement.body);

        case .BREAK_STATEMENT;
        case .CONTINUE_STATEMENT;

        case .LABELED_STATEMENT;
            labeled_statement := cast(*Ast_Labeled_Statement) node;
            collect_globals(generator, labeled_statement.body);

        case .LOGICAL_EXPRESSION;
            logical_expression := cast(*Ast_Logical_Expression) node;

            collect_globals(generator, logical_expression.left);
            collect_globals(generator, logical_expression.right);

        case .UPDATE_EXPRESSION;
            update_expression := cast(*Ast_Update_Expression) node;
            collect_globals(generator, update_expression.argument);

        case .UNARY_EXPRESSION;
            unary_expression := cast(*Ast_Unary_Expression) node;
            collect_globals(generator, unary_expression.right);

        case .FOR_STATEMENT;
            for_statement := cast(*Ast_For_Statement) node;

            collect_globals(generator, for_statement.init);
            collect_globals(generator, for_statement.condition);
            collect_globals(generator, cast(*Ast_Node) for_statement.update);
            collect_globals(generator, for_statement.body);

        case .ARRAY_LITERAL;
            array_literal := cast(*Ast_Array_Literal) node;
            for array_literal.elements if it collect_globals(generator, it);

        case .OBJECT_LITERAL;
            object_literal := cast(*Ast_Object_Literal) node;
            for object_literal.properties {
                if it.key_expression collect_globals(generator, it.key_expression);
                collect_globals(generator, it.value);
            }

        case .SWITCH_STATEMENT;
            switch_statement := cast(*Ast_Switch_Statement) node;

            collect_globals(generator, switch_statement.discriminant);

            for switch_statement.cases {
                if  it.test       collect_globals(generator, it.test);
                for it.consequent collect_globals(generator, it);
            }
    }
}

allocate_register :: inline (generator: *Bytecode_Generator, destination_register: s32) -> u16 {
    if destination_register != -1 return cast(u16) destination_register;

    register := generator.next_register;
    generator.next_register += 1;

    if generator.current_function && generator.next_register > generator.current_function.locals_count {
        generator.current_function.locals_count = generator.next_register;
    }

    return register;
}

get_local_index :: (generator: *Bytecode_Generator, name: string) -> int {
    location := resolve_variable(generator, name);
    if location.type == .LOCAL {
        return location.index;
    }

    return -1;
}

resolve_variable :: (generator: *Bytecode_Generator, name: string) -> Variable_Location {
    index := -1;
    level := 0;
    is_const := false;

    current := generator;
    scope := current.current_scope;
    while current {
        while scope {
            for < scope.variables {
                if it == name {
                    index = scope.indices[it_index];
                    is_const = scope.is_const[it_index];
                    if name == "arguments" {
                        curr_find := generator;
                        while curr_find {
                            if curr_find.current_function && !(curr_find.current_function.flags & .ARROW) && !(curr_find.current_function.flags & .TOP_LEVEL) {
                                curr_find.current_function.flags |= .USES_ARGUMENTS;
                                break;
                            }
                            curr_find = curr_find.parent;
                        }
                    }
                    break;
                }
            }
            if index != -1 break;
            scope = scope.parent;
        }

        if index != -1 break;

        scope = current.captured_scope;
        current = current.parent;
        level  += 1;
    }

    if index != -1 {
        if level == 0 return .{ .LOCAL, index, 0, is_const };
        else          return .{ .UPVALUE, index, level, is_const };
    }

    for generator.program.globals {
        if it == name return .{ .GLOBAL, it_index, 0, false };
    }

    return .{ .NOT_FOUND, -1, 0, false };
}

store_local_or_global :: (generator: *Bytecode_Generator, name: string, register: u16, is_declaration: bool, is_const: bool, is_var: bool = false) {
    if generator.is_strict {
        if name == "eval" || name == "arguments" {
            generator.has_error = true;
            generator.error_message = tprint("SyntaxError: Cannot assign or bind to '%' in strict mode", name);
            return;
        }
    }

    instruction := Instruction.{
        arg1 = register,
    };

    if is_declaration {
        target_scope := generator.current_scope;
        if is_var && generator.function_scope {
            target_scope = generator.function_scope;
        }
        if !target_scope target_scope = generator.function_scope;

        if is_var && generator.is_direct_eval_function_code && target_scope == generator.function_scope {
            location := resolve_variable(generator, name);
            if location.type == .UPVALUE && location.level == cast(int) generator.direct_eval_var_env_level + 1 {
                instruction.op_code = .STORE_UPVALUE;
                instruction.imm = (cast(s32) location.level << 16) | cast(s32) location.index;
                emit_instruction(generator, instruction);
            } else {
                property_index := get_property_index(generator, name);
                instruction.op_code = .EVAL_SCOPE_DEFINE;
                instruction.imm = cast(s32) property_index;
                emit_instruction(generator, instruction);
            }
            return;
        }

        is_eval := generator.current_function && ((generator.current_function.flags & .EVAL_CODE) != 0);
        is_global := generator.current_function && (generator.current_function.flags & .TOP_LEVEL) && (target_scope == generator.function_scope) && (!is_eval || is_var);
        if is_global {
            index := add_global(generator, name, is_declared = !is_eval, is_lexical = !is_eval && !is_var, is_script_var = !is_eval && is_var);

            instruction.op_code = .STORE_GLOBAL;
            instruction.arg2 = 1;
            instruction.imm = cast(s32) index;
            if generator.current_function {
                emit_instruction(generator, instruction);
            }
            return;
        }

        for < existing_name, variable_index: target_scope.variables {
            if existing_name == name {
                existing_register := target_scope.indices[variable_index];
                tdz_found := false;
                for tdz_register, tdz_index: generator.tdz_registers {
                    if tdz_register == existing_register {
                        array_unordered_remove_by_index(*generator.tdz_registers, tdz_index);
                        tdz_found = true;
                        break;
                    }
                }
                if tdz_found {
                    instruction.op_code = .STORE_LOCAL;
                    instruction.imm = cast(s32) existing_register;
                    if generator.current_function {
                        emit_instruction(generator, instruction);
                    }
                    return;
                }
                break;
            }
        }

        index := allocate_register(generator, -1);
        while generator.locals.count <= index array_add(*generator.locals, "");
        generator.locals[index] = name;

        array_add(*target_scope.variables, name);
        array_add(*target_scope.indices, index);
        array_add(*target_scope.is_const, is_const);

        instruction.op_code = .STORE_LOCAL;
        instruction.imm = cast(s32) index;

        if generator.current_function {
            emit_instruction(generator, instruction);
            if index >= generator.current_function.locals_count generator.current_function.locals_count = index + 1;
        }
        return;
    }

    location := resolve_variable(generator, name);

    if location.is_const {
        generator.has_error = true;
        generator.error_message = "Assignment to constant variable.";
        return;
    }

    if location.type == {
        case .LOCAL;
            instruction.op_code = .STORE_LOCAL;
            instruction.imm = cast(s32) location.index;
            emit_instruction(generator, instruction);

        case .UPVALUE;
            instruction.op_code = .STORE_UPVALUE;
            instruction.imm = (cast(s32) location.level << 16) | cast(s32) location.index;
            emit_instruction(generator, instruction);

        case .GLOBAL;
            instruction.op_code = .STORE_GLOBAL;
            instruction.imm = cast(s32) location.index;
            emit_instruction(generator, instruction);

        case .NOT_FOUND;
            index := add_global(generator, name, is_declared = false);

            instruction.op_code = .STORE_GLOBAL;
            instruction.imm = cast(s32) index;
            emit_instruction(generator, instruction);
    }
}

load_const :: (generator: *Bytecode_Generator, register: u16, value: Value) {
    v := value;
    if v.type == .STRING v.s = copy_string(v.s,, context.default_allocator);
    index := generator.program.constants.count;

    array_add(*generator.program.constants, v);

    instruction := Instruction.{
        op_code = .LOAD_CONST,
        dest    = register,
        imm     = cast(s32) index,
    };

    emit_instruction(generator, instruction);
}

emit_eval_store_fallback :: (generator: *Bytecode_Generator, name: string, value_register: u16, is_declaration: bool, is_const: bool, is_var: bool) {
    stored_flag_register := allocate_register(generator, -1);
    property_index := get_property_index(generator, name);

    emit_instruction(generator, .{
        op_code = .EVAL_SCOPE_STORE,
        arg1    = value_register,
        arg2    = stored_flag_register,
        imm     = cast(s32) property_index,
    });

    jump_index := generator.current_function.instructions.count;
    emit_instruction(generator, .{
        op_code = .JUMP_IF_TRUE,
        arg1    = stored_flag_register,
    });

    store_local_or_global(generator, name, value_register, is_declaration, is_const, is_var);
    generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;
}

emit_with_store_fallback :: (generator: *Bytecode_Generator, holder_register: u16, name: string, value_register: u16, is_declaration: bool, is_const: bool, is_var: bool) {
    stored_flag_register := allocate_register(generator, -1);
    property_index := get_property_index(generator, name);

    emit_instruction(generator, .{
        op_code = .WITH_STORE,
        dest    = holder_register,
        arg1    = value_register,
        arg2    = stored_flag_register,
        imm     = cast(s32) property_index,
    });

    jump_index := generator.current_function.instructions.count;
    emit_instruction(generator, .{
        op_code = .JUMP_IF_TRUE,
        arg1    = stored_flag_register,
    });

    if !is_declaration && generator.in_direct_eval_scope && resolve_variable(generator, name).type != .LOCAL {
        emit_eval_store_fallback(generator, name, value_register, is_declaration, is_const, is_var);
    } else {
        store_local_or_global(generator, name, value_register, is_declaration, is_const, is_var);
    }
    generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;
}

emit_store :: (generator: *Bytecode_Generator, left: *Ast_Node, value_register: u16, is_declaration := false, is_const := false, is_var := false) {
    if left.kind == {
        case .IDENTIFIER;
            identifier := cast(*Ast_Identifier) left;
            if generator.with_depth > 0 && (is_var || !is_declaration) {
                holder_register := allocate_register(generator, -1);
                property_index := get_property_index(generator, identifier.name);
                emit_instruction(generator, .{
                    op_code = .WITH_RESOLVE,
                    dest    = holder_register,
                    imm     = cast(s32) property_index,
                });
                emit_with_store_fallback(generator, holder_register, identifier.name, value_register, is_declaration, is_const, is_var);
            } else if !is_declaration && generator.in_direct_eval_scope && resolve_variable(generator, identifier.name).type != .LOCAL {
                emit_eval_store_fallback(generator, identifier.name, value_register, is_declaration, is_const, is_var);
            } else {
                store_local_or_global(generator, identifier.name, value_register, is_declaration, is_const, is_var);
            }

        case .MEMBER_EXPRESSION;
            member_expression := cast(*Ast_Member_Expression) left;
            object_register := emit_expression(generator, member_expression.object);

            if member_expression.computed {
                property_register := emit_expression(generator, member_expression.property);

                instruction := Instruction.{
                    op_code = .COMPUTED_SET,
                    dest    = object_register,
                    arg1    = property_register,
                    arg2    = value_register,
                };

                emit_instruction(generator, instruction);
            } else {
                identifier := cast(*Ast_Identifier) member_expression.property;
                index      := get_property_index(generator, identifier.name);

                instruction := Instruction.{
                    op_code = .SET_FIELD,
                    dest    = object_register,
                    arg1    = value_register,
                    imm     = cast(s32) index,
                };

                emit_instruction(generator, instruction);
            }

        case .ASSIGNMENT_EXPRESSION;
            assignment := cast(*Ast_Assignment_Expression) left;

            undefined_register := generator.next_register;
            generator.next_register += 1;
            load_const(generator, undefined_register, .{ type = .UNDEFINED });

            cmp_register := generator.next_register;
            generator.next_register += 1;

            cmp_instruction := Instruction.{
                op_code = .STRICT_EQUAL,
                dest    = cmp_register,
                arg1    = value_register,
                arg2    = undefined_register,
            };

            emit_instruction(generator, cmp_instruction);

            jump_instruction := Instruction.{
                op_code = .JUMP_IF_FALSE,
                arg1    = cmp_register,
            };

            jump_index := generator.current_function.instructions.count;

            emit_instruction(generator, jump_instruction);

            default_value_register := emit_expression(generator, assignment.right);

            move_inst := Instruction.{
                op_code = .MOVE,
                dest    = value_register,
                arg1    = default_value_register,
            };

            emit_instruction(generator, move_inst);

            generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;

            emit_store(generator, assignment.left, value_register, is_declaration, is_const, is_var);

        case .ARRAY_LITERAL;
            emit_instruction(generator, Instruction.{
                op_code = .REQUIRE_ITERABLE,
                arg1    = value_register,
            });

            array_literal := cast(*Ast_Array_Literal) left;

            for array_literal.elements {
                if !it continue;

                if it.kind == .SPREAD_ELEMENT {
                    spread_element := cast(*Ast_Spread_Element) it;

                    slice_register := generator.next_register;

                    generator.next_register += 1;

                    instruction := Instruction.{
                        op_code = .ARRAY_SLICE,
                        dest    = slice_register,
                        arg1    = value_register,
                        imm     = cast(s32) it_index,
                    };

                    emit_instruction(generator, instruction);

                    emit_store(generator, spread_element.argument, slice_register, is_declaration, is_const, is_var);

                    break;
                } else {
                    index_register := generator.next_register;

                    generator.next_register += 1;

                    load_const(generator, index_register, .{ type = .NUMBER, number = cast(float64) it_index });

                    element_value_register := generator.next_register;

                    generator.next_register += 1;

                    instruction := Instruction.{
                        op_code = .ARRAY_GET,
                        dest    = element_value_register,
                        arg1    = value_register,
                        arg2    = index_register,
                    };

                    emit_instruction(generator, instruction);

                    emit_store(generator, it, element_value_register, is_declaration, is_const, is_var);
                }
            }

        case .OBJECT_LITERAL;
            emit_instruction(generator, Instruction.{
                op_code = .REQUIRE_OBJECT_COERCIBLE,
                arg1    = value_register,
            });

            object_literal := cast(*Ast_Object_Literal) left;

            for object_literal.properties {
                key_register: u16;
                if (it.flags & .COMPUTED) != 0 {
                    raw_key_register := emit_expression(generator, it.key_expression);
                    key_register = allocate_register(generator, -1);
                    emit_instruction(generator, .{
                        op_code = .TO_PROPERTY_KEY,
                        dest    = key_register,
                        arg1    = raw_key_register,
                    });
                } else {
                    key_register = allocate_register(generator, -1);
                    load_const(generator, key_register, .{ type = .STRING, s = it.key });
                }

                binding_identifier: *Ast_Identifier;
                initializer_expression: *Ast_Node;
                if it.value.kind == .IDENTIFIER {
                    binding_identifier = cast(*Ast_Identifier) it.value;
                } else if it.value.kind == .ASSIGNMENT_EXPRESSION {
                    assignment := cast(*Ast_Assignment_Expression) it.value;
                    if assignment.left.kind == .IDENTIFIER {
                        binding_identifier = cast(*Ast_Identifier) assignment.left;
                        initializer_expression = assignment.right;
                    }
                }

                if binding_identifier != null && generator.with_depth > 0 && (is_var || !is_declaration) {
                    holder_register := allocate_register(generator, -1);
                    property_index := get_property_index(generator, binding_identifier.name);
                    emit_instruction(generator, .{
                        op_code = .WITH_RESOLVE,
                        dest    = holder_register,
                        imm     = cast(s32) property_index,
                    });

                    element_value_register := allocate_register(generator, -1);
                    emit_instruction(generator, .{
                        op_code = .ARRAY_GET,
                        dest    = element_value_register,
                        arg1    = value_register,
                        arg2    = key_register,
                    });

                    if initializer_expression != null {
                        undefined_register := allocate_register(generator, -1);
                        load_const(generator, undefined_register, .{ type = .UNDEFINED });

                        compare_register := allocate_register(generator, -1);
                        emit_instruction(generator, .{
                            op_code = .STRICT_EQUAL,
                            dest    = compare_register,
                            arg1    = element_value_register,
                            arg2    = undefined_register,
                        });

                        jump_index := generator.current_function.instructions.count;
                        emit_instruction(generator, .{
                            op_code = .JUMP_IF_FALSE,
                            arg1    = compare_register,
                        });

                        default_value_register := emit_expression(generator, initializer_expression);
                        emit_instruction(generator, .{
                            op_code = .MOVE,
                            dest    = element_value_register,
                            arg1    = default_value_register,
                        });

                        generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;
                    }

                    emit_with_store_fallback(generator, holder_register, binding_identifier.name, element_value_register, is_declaration, is_const, is_var);
                } else {
                    element_value_register := allocate_register(generator, -1);
                    emit_instruction(generator, .{
                        op_code = .ARRAY_GET,
                        dest    = element_value_register,
                        arg1    = value_register,
                        arg2    = key_register,
                    });
                    emit_store(generator, it.value, element_value_register, is_declaration, is_const, is_var);
                }
            }
    }
}

emit_statement :: (generator: *Bytecode_Generator, node: *Ast_Node) {
    if !node return;

    if node.line > 0 then generator.current_line = cast(u32) node.line;

    if #complete node.kind == {
        case .EMPTY_STATEMENT;
        case .VARIABLE_DECLARATOR;
        case .VARIABLE_DECLARATION;
            variable_declaration := cast(*Ast_Variable_Declaration) node;

            for variable_declaration.declarations {
                is_const := variable_declaration.declaration_type == "const";
                is_var := variable_declaration.declaration_type == "var";

                if is_var && !it.init && !generator.is_strict && generator.current_function && (generator.current_function.flags & .EVAL_CODE) != 0 {
                    continue;
                }

                register: u16;

                if it.init {
                    register = emit_expression(generator, it.init);
                } else {
                    register = generator.next_register;
                    generator.next_register += 1;

                    copied_parameter := false;
                    if is_var && it.identifier && it.identifier.kind == .IDENTIFIER && generator.function_scope && generator.function_scope.parent {
                        identifier_name := (cast(*Ast_Identifier) it.identifier).name;
                        parent_scope := generator.function_scope.parent;
                        for < variable_name, variable_index: parent_scope.variables {
                            if variable_name == identifier_name {
                                emit_instruction(generator, .{
                                    op_code = .MOVE,
                                    dest    = register,
                                    arg1    = cast(u16) parent_scope.indices[variable_index],
                                });
                                copied_parameter = true;
                                break;
                            }
                        }
                    }

                    if !copied_parameter {
                        load_const(generator, register, .{ type = .UNDEFINED });
                    }
                }

                emit_store(generator, it.identifier, register, is_declaration = true, is_const = is_const, is_var = is_var);
            }

        case .FUNCTION_DECLARATION;
            function_declaration := cast(*Ast_Function_Declaration) node;

            is_global := generator.current_function && (generator.current_function.flags & .TOP_LEVEL);
            is_direct_eval_top_function := generator.is_direct_eval_function_code && generator.current_scope == generator.function_scope;

            if !is_global && !is_direct_eval_top_function {
                found := false;

                for generator.current_scope.variables {
                    if it == function_declaration.identifier.name {
                        found = true;
                        break;
                    }
                }

                if !found {
                    index := allocate_register(generator, -1);
                    while generator.locals.count <= index array_add(*generator.locals, "");
                    generator.locals[index] = function_declaration.identifier.name;

                    array_add(*generator.current_scope.variables, function_declaration.identifier.name);
                    array_add(*generator.current_scope.indices, index);
                    array_add(*generator.current_scope.is_const, false);
                }
            }


            new_function_scope := New(Lexical_Scope,, temp);
                new_function_scope.variables.allocator = temp;
                new_function_scope.indices.allocator = temp;
                new_function_scope.is_const.allocator = temp;
            nested_generator := Bytecode_Generator.{
                current_scope = new_function_scope,
                function_scope = new_function_scope,
                captured_scope = generator.current_scope,
                program              = generator.program,
                parent               = generator,
                next_register        = cast(u16) function_declaration.parameters.count,
                locals.allocator     = temp,
                loop_stack.allocator = temp,
                parameter_names.allocator = temp,
            };
            for parameter: function_declaration.parameters collect_identifiers(parameter, *nested_generator.parameter_names);
            nested_generator.in_direct_eval_scope = generator.in_direct_eval_scope || parameters_contain_direct_eval(function_declaration.parameters) || node_contains_direct_eval(cast(*Ast_Node) function_declaration.body);
            nested_generator.allow_new_target = true;
            nested_generator.allow_super_property = false;
            nested_generator.allow_super_call = false;

            bytecode_function := New(Bytecode_Function);

            name_str := ifx function_declaration.identifier then function_declaration.identifier.name else "default";
            bytecode_function.name            = copy_string(name_str);
            bytecode_function.arguments_count = function_declaration.parameters.count;
            if function_declaration.is_generator bytecode_function.flags |= .GENERATOR;
            if function_declaration.is_async bytecode_function.flags |= .ASYNC;

            is_strict_func := generator.is_strict;
            if function_declaration.body && function_declaration.body.kind == .BLOCK_STATEMENT {
                block := cast(*Ast_Block_Statement) function_declaration.body;
                if has_strict_directive(block.body) is_strict_func = true;
            }
            nested_generator.is_strict = is_strict_func;
            if is_strict_func bytecode_function.flags |= .IS_STRICT;

            for function_declaration.parameters {
                if !it continue;
                if it.kind == .SPREAD_ELEMENT {
                    spread := cast(*Ast_Spread_Element) it;
                    if spread.argument && spread.argument.kind == .IDENTIFIER {
                        identifier := cast(*Ast_Identifier) spread.argument;
                        array_add(*nested_generator.locals, identifier.name);
                        array_add(*nested_generator.function_scope.variables, identifier.name);
                        array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                        array_add(*nested_generator.function_scope.is_const, false);
                    } else {
                        array_add(*nested_generator.locals, "");
                    }
                    bytecode_function.flags |= .REST_PARAMETER;
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                } else if it.kind == .ASSIGNMENT_EXPRESSION {
                    assign_expr := cast(*Ast_Assignment_Expression) it;
                    if assign_expr.left && assign_expr.left.kind == .IDENTIFIER {
                        identifier := cast(*Ast_Identifier) assign_expr.left;
                        array_add(*nested_generator.locals, identifier.name);
                        array_add(*nested_generator.function_scope.variables, identifier.name);
                        array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                        array_add(*nested_generator.function_scope.is_const, false);
                    } else {
                        array_add(*nested_generator.locals, "");
                    }
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                } else if it.kind == .IDENTIFIER {
                    identifier := cast(*Ast_Identifier) it;
                    array_add(*nested_generator.locals, identifier.name);
                    array_add(*nested_generator.function_scope.variables, identifier.name);
                    array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                    array_add(*nested_generator.function_scope.is_const, false);
                } else {
                    array_add(*nested_generator.locals, "");
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                }
            }

            for function_declaration.parameters {
                if !it continue;
                is_simple := false;
                if it.kind == .IDENTIFIER is_simple = true;
                else if it.kind == .ASSIGNMENT_EXPRESSION && (cast(*Ast_Assignment_Expression) it).left && (cast(*Ast_Assignment_Expression) it).left.kind == .IDENTIFIER is_simple = true;
                else if it.kind == .SPREAD_ELEMENT && (cast(*Ast_Spread_Element) it).argument && (cast(*Ast_Spread_Element) it).argument.kind == .IDENTIFIER is_simple = true;

                if !is_simple {
                    pattern_identifiers: [..] string;
                    pattern_identifiers.allocator = temp;
                    collect_identifiers(it, *pattern_identifiers);
                    for identifier_name: pattern_identifiers {
                        found := false;
                        for nested_generator.locals if it == identifier_name { found = true; break; }
                        if !found {
                            array_add(*nested_generator.locals, identifier_name);
                            array_add(*nested_generator.function_scope.variables, identifier_name);
                            array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                            array_add(*nested_generator.function_scope.is_const, false);
                        }
                    }
                }
            }

            has_arguments_param := false;
            for function_declaration.parameters {
                if !it continue;
                pattern_identifiers: [..] string;
                pattern_identifiers.allocator = temp;
                collect_identifiers(it, *pattern_identifiers);
                for identifier_name: pattern_identifiers {
                    if identifier_name == "arguments" has_arguments_param = true;
                }
            }

            if !has_arguments_param {
                array_add(*nested_generator.locals, "arguments");
                array_add(*nested_generator.function_scope.variables, "arguments");
                array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                array_add(*nested_generator.function_scope.is_const, false);
                bytecode_function.arguments_register = cast(u16) (nested_generator.locals.count - 1);
                nested_generator.next_register += 1;
            }

            nested_generator.current_function = bytecode_function;

            nested_generator_ptr := New(Bytecode_Generator,, temp);
            nested_generator_ptr.* = nested_generator;
            array_add(*generator.program.deferred_functions, .{ bytecode_function, cast(*Ast_Node) function_declaration, nested_generator_ptr });

            array_add(*generator.program.functions, bytecode_function);

            function_index := generator.program.functions.count - 1;

            register := generator.next_register;

            generator.next_register += 1;

            instruction := Instruction.{
                op_code = .LOAD_FUNC,
                dest    = register,
                imm     = cast(s32) function_index,
            };

            emit_instruction(generator, instruction);

            if is_direct_eval_top_function {
                store_local_or_global(generator, function_declaration.identifier.name, register, true, false, true);
            } else {
                store_local_or_global(generator, function_declaration.identifier.name, register, is_global, false, is_global);
            }

        case .RETURN_STATEMENT;
            return_statement := cast(*Ast_Return_Statement) node;

            register: u16 = 0;

            if return_statement.argument {
                register = emit_expression(generator, return_statement.argument);
            } else {
                register = allocate_register(generator, -1);
                load_const(generator, register, .{ type = .UNDEFINED });
            }

            if generator.try_depth > 0 {
                for 1..generator.try_depth {
                    emit_instruction(generator, Instruction.{ op_code = .POP_TRY_CONTEXT });
                }
            }

            instruction := Instruction.{
                op_code = .RETURN,
                arg1    = register,
            };

            emit_instruction(generator, instruction);

        case .EXPRESSION_STATEMENT;
            expression_statement := cast(*Ast_Expression_Statement) node;
            expression_register := emit_expression(generator, expression_statement.expression);
            if generator.completion_register != -1 {
                emit_instruction(generator, .{
                    op_code = .MOVE,
                    dest    = cast(u16) generator.completion_register,
                    arg1    = expression_register,
                });
            }

        case .BLOCK_STATEMENT;
            block_statement := cast(*Ast_Block_Statement) node;

            new_scope := New(Lexical_Scope,, temp);
                new_scope.variables.allocator = temp;
                new_scope.indices.allocator = temp;
                new_scope.is_const.allocator = temp;
            new_scope.parent = generator.current_scope;
            generator.current_scope = new_scope;

            for block_statement.body emit_statement(generator, it);

            generator.current_scope = new_scope.parent;

        case .IF_STATEMENT;
            if_statement := cast(*Ast_If_Statement) node;

            condition_register := emit_expression(generator, if_statement.condition);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            jump_if_false_instruction := Instruction.{
                op_code = .JUMP_IF_FALSE,
                arg1    = condition_register,
            };

            jump_if_false_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, jump_if_false_instruction);

            emit_statement(generator, if_statement.then_branch);

            if if_statement.else_branch {
                jump_instruction := Instruction.{
                    op_code = .JUMP,
                };

                jump_index := generator.current_function.instructions.count;

                array_add(*generator.current_function.instructions, jump_instruction);

                generator.current_function.instructions[jump_if_false_index].imm = cast(s32) generator.current_function.instructions.count;

                emit_statement(generator, if_statement.else_branch);

                generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;
            } else {
                generator.current_function.instructions[jump_if_false_index].imm = cast(s32) generator.current_function.instructions.count;
            }

        case .WHILE_STATEMENT;
            while_statement := cast(*Ast_While_Statement) node;

            loop_context := Loop_Context.{
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                continue_target          = generator.current_function.instructions.count,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            loop_start_index := generator.current_function.instructions.count;

            jump_if_false_index := -1;

            if while_statement.condition.kind == .BINARY_EXPRESSION {
                binary_expression := cast(*Ast_Binary_Expression) while_statement.condition;

                if binary_expression.op == "<" {
                    left  := emit_expression(generator, binary_expression.left);
                    right := emit_expression(generator, binary_expression.right);
                }
            }

            condition_register := emit_expression(generator, while_statement.condition);

            jump_if_false_instruction := Instruction.{
                op_code = .JUMP_IF_FALSE,
                arg1    = condition_register,
            };

            jump_if_false_index = generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, jump_if_false_instruction);

            emit_statement(generator, while_statement.body);

            jump_back_instruction := Instruction.{
                op_code = .JUMP,
                imm     = cast(s32) loop_start_index,
            };

            array_add(*generator.current_function.instructions, jump_back_instruction);

            end_pc := generator.current_function.instructions.count;

            generator.current_function.instructions[jump_if_false_index].imm = cast(s32) end_pc;

            loop_context_finished := *generator.loop_stack[generator.loop_stack.count - 1];

            for loop_context_finished.break_jumps generator.current_function.instructions[it].imm = cast(s32) end_pc;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            generator.loop_stack.count -= 1;

        case .DO_WHILE_STATEMENT;
            do_while_statement := cast(*Ast_Do_While_Statement) node;

            loop_context := Loop_Context.{
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                continue_target          = -1,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            loop_start_index := generator.current_function.instructions.count;

            emit_statement(generator, do_while_statement.body);

            continue_target := generator.current_function.instructions.count;

            condition_register := emit_expression(generator, do_while_statement.condition);

            jump_if_true_instruction := Instruction.{
                op_code = .JUMP_IF_TRUE,
                arg1    = condition_register,
                imm     = cast(s32) loop_start_index,
            };
            array_add(*generator.current_function.instructions, jump_if_true_instruction);

            end_pc := generator.current_function.instructions.count;

            loop_context_finished := *generator.loop_stack[generator.loop_stack.count - 1];

            for loop_context_finished.continue_jumps generator.current_function.instructions[it].imm = cast(s32) continue_target;
            for loop_context_finished.break_jumps generator.current_function.instructions[it].imm = cast(s32) end_pc;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            generator.loop_stack.count -= 1;

        case .WITH_STATEMENT;
            with_statement := cast(*Ast_With_Statement) node;
            if generator.is_strict {
                generator.has_error = true;
                generator.error_message = "SyntaxError: Strict mode code may not include a with statement";
                return;
            }
            object_register := emit_expression(generator, with_statement.object);
            emit_instruction(generator, .{
                op_code = .PUSH_WITH,
                arg1    = object_register,
            });
            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }
            generator.with_depth += 1;
            emit_statement(generator, with_statement.body);
            generator.with_depth -= 1;
            emit_instruction(generator, .{
                op_code = .POP_WITH,
            });

        case .FOR_STATEMENT;
            for_statement := cast(*Ast_For_Statement) node;

            is_lexical := false;
            if for_statement.init && for_statement.init.kind == .VARIABLE_DECLARATION {
                variable_declaration := cast(*Ast_Variable_Declaration) for_statement.init;
                if variable_declaration.declaration_type == "let" || variable_declaration.declaration_type == "const" {
                    is_lexical = true;
                }
            }

            if for_statement.init emit_statement(generator, for_statement.init);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            loop_start_index := generator.current_function.instructions.count;

            jump_if_false_index := -1;

            if for_statement.condition && for_statement.condition.kind == .BINARY_EXPRESSION {
                binary_expression := cast(*Ast_Binary_Expression) for_statement.condition;

                if binary_expression.op == "<" && binary_expression.left.kind == .IDENTIFIER && binary_expression.right.kind == .LITERAL_NUMBER {
                    identifier := cast(*Ast_Identifier) binary_expression.left;

                    local_index := -1;

                    local_index = get_local_index(generator, identifier.name);

                    if local_index != -1 {
                        literal_number := cast(*Ast_Literal_Number) binary_expression.right;

                        const_index := -1;

                        for generator.program.constants {
                            if it.type == .NUMBER && it.number == literal_number.value {
                                const_index = it_index;
                                break;
                            }
                        }

                        if const_index == -1 {
                            const_index = generator.program.constants.count;
                            array_add(*generator.program.constants, .{ type = .NUMBER, number = literal_number.value });
                        }

                        if const_index <= 255 {
                            jump_to_body_instruction := Instruction.{
                                op_code = .JUMP_IF_LOCAL_LESS_THAN_CONST,
                                dest    = cast(u16) local_index,
                                arg1    = cast(u16) const_index,
                            };

                            jump_to_body_index := generator.current_function.instructions.count;

                            array_add(*generator.current_function.instructions, jump_to_body_instruction);

                            jump_to_end_instruction := Instruction.{
                                op_code = .JUMP,
                            };

                            jump_to_end_index := generator.current_function.instructions.count;

                            array_add(*generator.current_function.instructions, jump_to_end_instruction);

                            jump_if_false_index = jump_to_end_index;

                            generator.current_function.instructions[jump_to_body_index].imm = cast(s32) generator.current_function.instructions.count;
                        }
                    }
                }
            }

            if jump_if_false_index == -1 && for_statement.condition {
                if for_statement.condition.kind == .BINARY_EXPRESSION {
                    binary_expression := cast(*Ast_Binary_Expression) for_statement.condition;

                    if binary_expression.op == "<" && binary_expression.left.kind == .IDENTIFIER && binary_expression.right.kind == .IDENTIFIER {
                        left_register  := emit_expression(generator, binary_expression.left);
                        right_register := emit_expression(generator, binary_expression.right);

                        jump_to_body_instruction := Instruction.{
                            op_code = .JUMP_IF_LESS_THAN,
                            arg1    = left_register,
                            arg2    = right_register,
                        };

                        jump_to_body_index := generator.current_function.instructions.count;

                        array_add(*generator.current_function.instructions, jump_to_body_instruction);

                        jump_to_end_instruction := Instruction.{
                            op_code = .JUMP,
                        };

                        jump_to_end_index := generator.current_function.instructions.count;

                        array_add(*generator.current_function.instructions, jump_to_end_instruction);

                        jump_if_false_index = jump_to_end_index;

                        generator.current_function.instructions[jump_to_body_index].imm = cast(s32) generator.current_function.instructions.count;
                    } else {
                        condition_register := emit_expression(generator, for_statement.condition);

                        jump_if_false_instruction := Instruction.{
                            op_code = .JUMP_IF_FALSE,
                            arg1    = condition_register,
                        };

                        jump_if_false_index = generator.current_function.instructions.count;

                        array_add(*generator.current_function.instructions, jump_if_false_instruction);
                    }
                } else {
                    condition_register := emit_expression(generator, for_statement.condition);

                    jump_if_false_instruction := Instruction.{
                        op_code = .JUMP_IF_FALSE,
                        arg1    = condition_register,
                    };

                    jump_if_false_index = generator.current_function.instructions.count;

                    array_add(*generator.current_function.instructions, jump_if_false_instruction);
                }
            }

            loop_context := Loop_Context.{
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                continue_target          = -1,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .NEW_ITERATION_ENV });

            emit_statement(generator, for_statement.body);

            continue_target := generator.current_function.instructions.count;

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

            if for_statement.update emit_expression(generator, for_statement.update);

            jump_back_instruction := Instruction.{
                op_code = .JUMP,
                imm     = cast(s32) loop_start_index,
            };

            array_add(*generator.current_function.instructions, jump_back_instruction);

            end_pc := generator.current_function.instructions.count;

            if jump_if_false_index != -1 generator.current_function.instructions[jump_if_false_index].imm = cast(s32) end_pc;

            loop_context_finished := generator.loop_stack[generator.loop_stack.count - 1];

            generator.loop_stack.count -= 1;

            for loop_context_finished.break_jumps    generator.current_function.instructions[it].imm = cast(s32) end_pc;
            for loop_context_finished.continue_jumps generator.current_function.instructions[it].imm = cast(s32) continue_target;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

        case .FOR_OF_STATEMENT;
            for_of_statement := cast(*Ast_For_Of_Statement) node;

            is_lexical := false;
            if for_of_statement.left.kind == .VARIABLE_DECLARATION {
                variable_declaration := cast(*Ast_Variable_Declaration) for_of_statement.left;
                if variable_declaration.declaration_type == "let" || variable_declaration.declaration_type == "const" {
                    is_lexical = true;
                }
            }

            iterable_register := emit_expression(generator, for_of_statement.right);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            value_register := generator.next_register;

            generator.next_register += 1;

            iterator_index_register := generator.next_register;
            generator.next_register += 1;

            const_index := generator.program.constants.count;
            array_add(*generator.program.constants, .{ type = .NUMBER, number = 0.0 });

            init_index_instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = iterator_index_register,
                imm     = cast(s32) const_index,
            };
            array_add(*generator.current_function.instructions, init_index_instruction);

            loop_start_pc := generator.current_function.instructions.count;

            loop_context := Loop_Context.{
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                continue_target          = -1,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            next_instruction := Instruction.{
                op_code = .ITERATOR_NEXT,
                dest    = value_register,
                arg1    = iterable_register,
                arg2    = iterator_index_register,
            };

            next_instruction_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, next_instruction);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .NEW_ITERATION_ENV });

            loop_scope: *Lexical_Scope;
            if is_lexical {
                loop_scope = New(Lexical_Scope,, temp);
                loop_scope.variables.allocator = temp;
                loop_scope.indices.allocator = temp;
                loop_scope.is_const.allocator = temp;
                loop_scope.parent = generator.current_scope;
                generator.current_scope = loop_scope;
            }

            if for_of_statement.left.kind == .VARIABLE_DECLARATION {
                variable_declaration := cast(*Ast_Variable_Declaration) for_of_statement.left;
                is_const := variable_declaration.declaration_type == "const";
                is_var := variable_declaration.declaration_type == "var";
                if variable_declaration.declarations.count > 0 {
                    emit_store(generator, variable_declaration.declarations[0].identifier, value_register, is_declaration = true, is_const = is_const, is_var = is_var);
                }
            } else {
                emit_store(generator, for_of_statement.left, value_register);
            }

            emit_statement(generator, for_of_statement.body);

            if is_lexical {
                generator.current_scope = loop_scope.parent;
            }

            continue_target := generator.current_function.instructions.count;
            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

            jump_back_instruction := Instruction.{
                op_code = .JUMP,
                imm     = cast(s32) loop_start_pc,
            };

            array_add(*generator.current_function.instructions, jump_back_instruction);

            end_pc := generator.current_function.instructions.count;

            generator.current_function.instructions[next_instruction_index].imm = cast(s32) end_pc;

            loop_context_finished := generator.loop_stack[generator.loop_stack.count - 1];

            generator.loop_stack.count -= 1;

            for loop_context_finished.break_jumps    generator.current_function.instructions[it].imm = cast(s32) end_pc;
            for loop_context_finished.continue_jumps generator.current_function.instructions[it].imm = cast(s32) continue_target;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

            close_instruction := Instruction.{
                op_code = .ITERATOR_CLOSE,
                arg1    = iterable_register,
            };

            array_add(*generator.current_function.instructions, close_instruction);

        case .FOR_IN_STATEMENT;
            for_in_statement := cast(*Ast_For_In_Statement) node;

            is_lexical := false;
            if for_in_statement.left.kind == .VARIABLE_DECLARATION {
                variable_declaration := cast(*Ast_Variable_Declaration) for_in_statement.left;
                if variable_declaration.declaration_type == "let" || variable_declaration.declaration_type == "const" {
                    is_lexical = true;
                }
            }

            object_register := emit_expression(generator, for_in_statement.right);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            iterable_register := generator.next_register;
            generator.next_register += 1;

            get_keys_instruction := Instruction.{
                op_code = .GET_KEYS,
                dest    = iterable_register,
                arg1    = object_register,
            };

            array_add(*generator.current_function.instructions, get_keys_instruction);

            value_register := generator.next_register;
            generator.next_register += 1;

            iterator_index_register := generator.next_register;
            generator.next_register += 1;

            const_index := generator.program.constants.count;
            array_add(*generator.program.constants, .{ type = .NUMBER, number = 0.0 });

            init_index_instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = iterator_index_register,
                imm     = cast(s32) const_index,
            };
            array_add(*generator.current_function.instructions, init_index_instruction);

            loop_start_pc := generator.current_function.instructions.count;

            loop_context := Loop_Context.{
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                continue_target          = -1,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            next_instruction := Instruction.{
                op_code = .ITERATOR_NEXT,
                dest    = value_register,
                arg1    = iterable_register,
                arg2    = iterator_index_register,
            };

            next_instruction_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, next_instruction);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .NEW_ITERATION_ENV });

            loop_scope: *Lexical_Scope;
            if is_lexical {
                loop_scope = New(Lexical_Scope,, temp);
                loop_scope.variables.allocator = temp;
                loop_scope.indices.allocator = temp;
                loop_scope.is_const.allocator = temp;
                loop_scope.parent = generator.current_scope;
                generator.current_scope = loop_scope;
            }

            if for_in_statement.left.kind == .VARIABLE_DECLARATION {
                variable_declaration := cast(*Ast_Variable_Declaration) for_in_statement.left;
                is_const := variable_declaration.declaration_type == "const";
                is_var := variable_declaration.declaration_type == "var";
                if variable_declaration.declarations.count > 0 {
                    emit_store(generator, variable_declaration.declarations[0].identifier, value_register, is_declaration = true, is_const = is_const, is_var = is_var);
                }
            } else {
                emit_store(generator, for_in_statement.left, value_register);
            }

            emit_statement(generator, for_in_statement.body);

            if is_lexical {
                generator.current_scope = loop_scope.parent;
            }

            continue_target := generator.current_function.instructions.count;
            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

            jump_back_instruction := Instruction.{
                op_code = .JUMP,
                imm     = cast(s32) loop_start_pc,
            };

            array_add(*generator.current_function.instructions, jump_back_instruction);

            end_pc := generator.current_function.instructions.count;

            generator.current_function.instructions[next_instruction_index].imm = cast(s32) end_pc;

            loop_context_finished := generator.loop_stack[generator.loop_stack.count - 1];

            generator.loop_stack.count -= 1;

            for loop_context_finished.break_jumps    generator.current_function.instructions[it].imm = cast(s32) end_pc;
            for loop_context_finished.continue_jumps generator.current_function.instructions[it].imm = cast(s32) continue_target;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            if is_lexical array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_ENV });

            close_instruction := Instruction.{
                op_code = .ITERATOR_CLOSE,
                arg1    = iterable_register,
            };

            array_add(*generator.current_function.instructions, close_instruction);


        case .THROW_STATEMENT;
            throw_statement := cast(*Ast_Throw_Statement) node;

            argument_register := emit_expression(generator, throw_statement.argument);

            instruction := Instruction.{
                op_code = .THROW,
                arg1    = argument_register,
            };

            emit_instruction(generator, instruction);

        case .IMPORT_STATEMENT;
            import_statement := cast(*Ast_Import_Statement) node;

            source_index := generator.program.constants.count;

            array_add(*generator.program.constants, .{ type = .STRING, s = import_statement.source.value });

            module_register := generator.next_register;

            generator.next_register += 1;

            instruction := Instruction.{
                op_code = .IMPORT,
                dest    = module_register,
                imm     = cast(s32) source_index,
            };

            if generator.current_function        array_add(*generator.current_function.instructions, instruction);
            if import_statement.namespace_import store_local_or_global(generator, import_statement.namespace_import.name, module_register, true, false);

            if import_statement.default_import {
                property_index := get_property_index(generator, "default");

                default_register := generator.next_register;

                generator.next_register += 1;

                get_field_instruction := Instruction.{
                    op_code = .GET_FIELD,
                    dest    = default_register,
                    arg1    = module_register,
                    imm     = cast(s32) property_index,
                };

                emit_instruction(generator, get_field_instruction);

                store_local_or_global(generator, import_statement.default_import.name, default_register, true, false);
            }

            for import_statement.specifiers {
                property_index := get_property_index(generator, it.imported.name);

                value_register := generator.next_register;

                generator.next_register += 1;

                get_field_instruction := Instruction.{
                    op_code = .GET_FIELD,
                    dest    = value_register,
                    arg1    = module_register,
                    imm     = cast(s32) property_index,
                };

                emit_instruction(generator, get_field_instruction);

                store_local_or_global(generator, it.local.name, value_register, true, false);
            }

        case .EXPORT_STATEMENT;
            export_statement := cast(*Ast_Export_Statement) node;

            if export_statement.is_default {
                value_register := emit_expression(generator, export_statement.declaration);

                export_instruction := Instruction.{
                    op_code = .EXPORT,
                    arg1    = value_register,
                    imm     = -1,
                };

                emit_instruction(generator, export_instruction);
            } else if export_statement.source {
                source_index := generator.program.constants.count;

                array_add(*generator.program.constants, .{ type = .STRING, s = export_statement.source.value });

                module_register := generator.next_register;

                generator.next_register += 1;

                import_instruction := Instruction.{
                    op_code = .IMPORT,
                    dest    = module_register,
                    imm     = cast(s32) source_index,
                };

                emit_instruction(generator, import_instruction);

                if export_statement.specifiers.count == 0 {
                    export_instruction := Instruction.{
                        op_code = .EXPORT,
                        arg1    = module_register,
                        imm     = -2,
                    };

                    emit_instruction(generator, export_instruction);
                } else {
                    for export_statement.specifiers {
                        property_index := get_property_index(generator, it.local.name);

                        value_register := generator.next_register;

                        generator.next_register += 1;

                        get_field_instruction := Instruction.{
                            op_code = .GET_FIELD,
                            dest    = value_register,
                            arg1    = module_register,
                            imm     = cast(s32) property_index,
                        };

                        emit_instruction(generator, get_field_instruction);

                        exported_index := get_property_index(generator, it.exported.name);

                        export_instruction := Instruction.{
                            op_code = .EXPORT,
                            arg1    = value_register,
                            imm     = cast(s32) exported_index,
                        };

                        emit_instruction(generator, export_instruction);
                    }
                }
            } else if export_statement.specifiers.count > 0 {
                for export_statement.specifiers {
                    value_register := emit_expression(generator, xx it.local);

                    exported_index := get_property_index(generator, it.exported.name);

                    export_instruction := Instruction.{
                        op_code = .EXPORT,
                        arg1    = value_register,
                        imm     = cast(s32) exported_index,
                    };

                    emit_instruction(generator, export_instruction);
                }
            } else if export_statement.declaration {
                emit_statement(generator, export_statement.declaration);

                if export_statement.declaration.kind == .VARIABLE_DECLARATION {
                    variable_declaration := cast(*Ast_Variable_Declaration) export_statement.declaration;

                    for variable_declaration.declarations {
                        if it.identifier.kind == .IDENTIFIER {
                            identifier_register := emit_expression(generator, it.identifier);

                            prop_index := get_property_index(generator, (cast(*Ast_Identifier) it.identifier).name);

                            export_instruction := Instruction.{
                                op_code = .EXPORT,
                                arg1    = identifier_register,
                                imm     = cast(s32) prop_index,
                            };

                            emit_instruction(generator, export_instruction);
                        }
                    }
                } else if export_statement.declaration.kind == .FUNCTION_DECLARATION {
                    function_declaration := cast(*Ast_Function_Declaration) export_statement.declaration;

                    identifier_register := emit_expression(generator, xx function_declaration.identifier);

                    prop_index := get_property_index(generator, function_declaration.identifier.name);

                    export_instruction := Instruction.{
                        op_code = .EXPORT,
                        arg1    = identifier_register,
                        imm     = cast(s32) prop_index,
                    };

                    emit_instruction(generator, export_instruction);
                }
            }

        case .UNARY_EXPRESSION;
            emit_expression(generator, node);

        case .YIELD_EXPRESSION;
            emit_expression(generator, node);

        case .AWAIT_EXPRESSION;
            emit_expression(generator, node);

        case .IMPORT_EXPRESSION;
            emit_expression(generator, node);

        case .UPDATE_EXPRESSION;
            emit_expression(generator, node);

        case .LOGICAL_EXPRESSION;
            emit_expression(generator, node);

        case .TRY_STATEMENT;
            try_statement := cast(*Ast_Try_Statement) node;

            has_exception_register: u16;
            exception_value_register: u16;
            finally_try_context_index: int = -1;

            if try_statement.finally_block {
                has_exception_register = generator.next_register; generator.next_register += 1;
                exception_value_register = generator.next_register; generator.next_register += 1;

                false_value := Value.{ type = .BOOLEAN, boolean = false };
                load_const(generator, has_exception_register, false_value);

                finally_try_context_index = generator.current_function.instructions.count;
                try_context_instruction := Instruction.{ op_code = .TRY_CONTEXT, arg1 = exception_value_register };
                array_add(*generator.current_function.instructions, try_context_instruction);
            }

            catch_pc := -1;
            catch_register: u16 = 65535;
            jump_over_catch_index := -1;

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            if try_statement.catch_block {
                try_context_index := generator.current_function.instructions.count;

                try_context_instruction := Instruction.{
                    op_code = .TRY_CONTEXT,
                };

                array_add(*generator.current_function.instructions, try_context_instruction);

                if try_statement.catch_parameter {
                    catch_register = generator.next_register;
                    generator.next_register += 1;
                }

                generator.try_depth += 1;
                emit_statement(generator, cast(*Ast_Node) try_statement.try_block);
                generator.try_depth -= 1;

                pop_instruction := Instruction.{
                    op_code = .POP_TRY_CONTEXT,
                };
                array_add(*generator.current_function.instructions, pop_instruction);

                jump_over_catch_instruction := Instruction.{ op_code = .JUMP };
                jump_over_catch_index = generator.current_function.instructions.count;
                array_add(*generator.current_function.instructions, jump_over_catch_instruction);

                catch_pc = generator.current_function.instructions.count;
                generator.current_function.instructions[try_context_index].imm = cast(s32) catch_pc;
                generator.current_function.instructions[try_context_index].arg1 = catch_register;

                catch_scope := New(Lexical_Scope,, temp);
                catch_scope.variables.allocator = temp;
                catch_scope.indices.allocator = temp;
                catch_scope.is_const.allocator = temp;
                catch_scope.variables.allocator = temp;
                catch_scope.indices.allocator = temp;
                catch_scope.is_const.allocator = temp;
                catch_scope.parent = generator.current_scope;
                generator.current_scope = catch_scope;

                if try_statement.catch_parameter {
                    local_index := allocate_register(generator, -1);
                    while generator.locals.count <= local_index array_add(*generator.locals, "");
                    generator.locals[local_index] = try_statement.catch_parameter.name;

                    array_add(*catch_scope.variables, try_statement.catch_parameter.name);
                    array_add(*catch_scope.indices, local_index);
                    array_add(*catch_scope.is_const, false);

                    instruction := Instruction.{ op_code = .STORE_LOCAL, arg1 = catch_register, imm = cast(s32) local_index };
                    emit_instruction(generator, instruction);
                }

                if generator.completion_register != -1 {
                    load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
                }

                emit_statement(generator, cast(*Ast_Node) try_statement.catch_block);

                generator.current_scope = catch_scope.parent;

                generator.current_function.instructions[jump_over_catch_index].imm = cast(s32) generator.current_function.instructions.count;
            } else {
                generator.try_depth += 1;
                emit_statement(generator, cast(*Ast_Node) try_statement.try_block);
                generator.try_depth -= 1;
            }

            if try_statement.finally_block {
                array_add(*generator.current_function.instructions, Instruction.{ op_code = .POP_TRY_CONTEXT });

                jump_to_finally_index := generator.current_function.instructions.count;
                array_add(*generator.current_function.instructions, Instruction.{ op_code = .JUMP });

                finally_stub_pc := generator.current_function.instructions.count;
                generator.current_function.instructions[finally_try_context_index].imm = cast(s32) finally_stub_pc;

                true_value := Value.{ type = .BOOLEAN, boolean = true };
                load_const(generator, has_exception_register, true_value);

                finally_block_pc := generator.current_function.instructions.count;
                generator.current_function.instructions[jump_to_finally_index].imm = cast(s32) finally_block_pc;

                saved_completion_register := generator.completion_register;
                generator.completion_register = -1;
                emit_statement(generator, cast(*Ast_Node) try_statement.finally_block);
                generator.completion_register = saved_completion_register;

                jump_if_false_index := generator.current_function.instructions.count;
                array_add(*generator.current_function.instructions, Instruction.{ op_code = .JUMP_IF_FALSE, arg1 = has_exception_register });

                array_add(*generator.current_function.instructions, Instruction.{ op_code = .THROW, arg1 = exception_value_register });

                generator.current_function.instructions[jump_if_false_index].imm = cast(s32) generator.current_function.instructions.count;
            }

        case .SWITCH_STATEMENT;
            switch_statement := cast(*Ast_Switch_Statement) node;

            discriminant_register := emit_expression(generator, switch_statement.discriminant);

            if generator.completion_register != -1 {
                load_const(generator, cast(u16) generator.completion_register, .{ type = .UNDEFINED });
            }

            loop_context := Loop_Context.{
                is_switch                = true,
                continue_jumps.allocator = temp,
                break_jumps.allocator    = temp,
                try_depth                = generator.try_depth,
                label                    = generator.pending_label,
            };
            generator.pending_label = "";

            array_add(*generator.loop_stack, loop_context);

            case_test_jumps: [..] int;
            case_test_jumps.allocator = temp;

            for switch_statement.cases {
                if it.test {
                    test_register := emit_expression(generator, it.test);

                    eq_register := generator.next_register;

                    generator.next_register += 1;

                    equal_instruction := Instruction.{
                        op_code = .STRICT_EQUAL,
                        dest    = eq_register,
                        arg1    = discriminant_register,
                        arg2    = test_register,
                    };

                    array_add(*generator.current_function.instructions, equal_instruction);

                    jump_instruction := Instruction.{
                        op_code = .JUMP_IF_TRUE,
                        arg1    = eq_register,
                    };

                    array_add(*generator.current_function.instructions, jump_instruction);
                    array_add(*case_test_jumps, generator.current_function.instructions.count - 1);
                }
            }

            jump_to_default_or_end_index := generator.current_function.instructions.count;

            jump_instruction := Instruction.{
                op_code = .JUMP,
            };

            array_add(*generator.current_function.instructions, jump_instruction);

            case_pcs: [..] int;
            case_pcs.allocator = temp;

            default_pc := -1;

            for switch_statement.cases {
                current_pc := generator.current_function.instructions.count;

                array_add(*case_pcs, current_pc);

                if !it.test default_pc = current_pc;

                for it.consequent emit_statement(generator, it);
            }

            end_pc := generator.current_function.instructions.count;

            case_index := 0;
            for switch_statement.cases {
                if it.test {
                    generator.current_function.instructions[case_test_jumps[case_index]].imm = cast(s32) case_pcs[it_index];
                    case_index += 1;
                }
            }

            if default_pc != -1 generator.current_function.instructions[jump_to_default_or_end_index].imm = cast(s32) default_pc;
            else                generator.current_function.instructions[jump_to_default_or_end_index].imm = cast(s32) end_pc;

            loop_context_finished := *generator.loop_stack[generator.loop_stack.count - 1];

            for loop_context_finished.break_jumps generator.current_function.instructions[it].imm = cast(s32) end_pc;

            array_reset(*loop_context_finished.break_jumps);
            array_reset(*loop_context_finished.continue_jumps);

            generator.loop_stack.count -= 1;

        case .LABELED_STATEMENT;
            labeled_statement := cast(*Ast_Labeled_Statement) node;
            is_loop_or_switch := false;
            if labeled_statement.body {
                statement_kind := labeled_statement.body.kind;
                if statement_kind == .WHILE_STATEMENT || statement_kind == .DO_WHILE_STATEMENT || statement_kind == .FOR_STATEMENT || statement_kind == .FOR_IN_STATEMENT || statement_kind == .FOR_OF_STATEMENT || statement_kind == .SWITCH_STATEMENT {
                    is_loop_or_switch = true;
                }
            }

            if is_loop_or_switch {
                old_label := generator.pending_label;
                generator.pending_label = labeled_statement.label;
                emit_statement(generator, labeled_statement.body);
                generator.pending_label = old_label;
            } else {
                loop_context := Loop_Context.{
                    continue_jumps.allocator = temp,
                    break_jumps.allocator    = temp,
                    continue_target          = -1,
                    try_depth                = generator.try_depth,
                    label                    = labeled_statement.label,
                };
                array_add(*generator.loop_stack, loop_context);

                emit_statement(generator, labeled_statement.body);

                end_pc := generator.current_function.instructions.count;
                loop_context_finished := *generator.loop_stack[generator.loop_stack.count - 1];
                for loop_context_finished.break_jumps generator.current_function.instructions[it].imm = cast(s32) end_pc;
                array_reset(*loop_context_finished.break_jumps);
                array_reset(*loop_context_finished.continue_jumps);
                generator.loop_stack.count -= 1;
            }

        case .BREAK_STATEMENT;
            break_statement := cast(*Ast_Break_Statement) node;
            if generator.loop_stack.count == 0 {
                generator.has_error = true;
                generator.error_message = "Error: break statement outside of loop or switch\n";

                return;
            }

            target_index := generator.loop_stack.count - 1;
            if break_statement.label != "" {
                found := false;
                stack_index := generator.loop_stack.count - 1;
                while stack_index >= 0 {
                    if generator.loop_stack[stack_index].label == break_statement.label {
                        target_index = stack_index;
                        found = true;
                        break;
                    }
                    stack_index -= 1;
                }
                if !found {
                    generator.has_error = true;
                    generator.error_message = tprint("Error: Uncaught SyntaxError: Undefined label '%'\n", break_statement.label);
                    return;
                }
            }

            loop_context_target := generator.loop_stack[target_index];
            if generator.try_depth > loop_context_target.try_depth {
                for 1..(generator.try_depth - loop_context_target.try_depth) {
                    emit_instruction(generator, Instruction.{ op_code = .POP_TRY_CONTEXT });
                }
            }

            instruction := Instruction.{
                op_code = .JUMP,
            };

            instruction_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, instruction);
            array_add(*generator.loop_stack[target_index].break_jumps, instruction_index);

        case .CONTINUE_STATEMENT;
            continue_statement := cast(*Ast_Continue_Statement) node;
            found_loop := false;

            stack_index := generator.loop_stack.count - 1;
            while stack_index >= 0 {
                loop_context := *generator.loop_stack[stack_index];
                match := false;
                if continue_statement.label != "" {
                    if loop_context.label == continue_statement.label match = true;
                } else {
                    if !loop_context.is_switch match = true;
                }

                if match {
                    if generator.try_depth > loop_context.try_depth {
                        for 1..(generator.try_depth - loop_context.try_depth) {
                            emit_instruction(generator, Instruction.{ op_code = .POP_TRY_CONTEXT });
                        }
                    }

                    instruction := Instruction.{
                        op_code = .JUMP,
                    };

                    if loop_context.continue_target != -1 {
                        instruction.imm = cast(s32) loop_context.continue_target;
                    } else {
                        instruction_index := generator.current_function.instructions.count;
                        array_add(*loop_context.continue_jumps, instruction_index);
                    }

                    array_add(*generator.current_function.instructions, instruction);

                    found_loop = true;

                    break;
                }

                stack_index -= 1;
            }

            if !found_loop {
                generator.has_error = true;
                generator.error_message = "Error: continue statement outside of loop\n";

                return;
            }

        case .PROGRAM;
        case .CASE_CLAUSE;
        case .MEMBER_EXPRESSION;
        case .BINARY_EXPRESSION;
        case .LITERAL_NUMBER;
        case .LITERAL_BIGINT;
        case .LITERAL_STRING;
        case .LITERAL_REGEXP;
        case .IDENTIFIER;
        case .OBJECT_LITERAL;
        case .CALL_EXPRESSION;
        case .NEW_EXPRESSION;
        case .ASSIGNMENT_EXPRESSION;
        case .ARRAY_LITERAL;
        case .FUNCTION_EXPRESSION;
        case .ARROW_FUNCTION_EXPRESSION;
        case .THIS_EXPRESSION;
        case .NEW_TARGET_EXPRESSION;
        case .CONDITIONAL_EXPRESSION;
        case .TEMPLATE_LITERAL;
        case .SPREAD_ELEMENT;
        case .CLASS_EXPRESSION;
        case .METHOD_DEFINITION;
        case .SUPER_EXPRESSION;
            emit_expression(generator, node);

        case .CLASS_DECLARATION;
            emit_class_declaration(generator, cast(*Ast_Class_Declaration) node);
        case .CLASS_BODY;
    }
}

emit_expression :: (generator: *Bytecode_Generator, node: *Ast_Node, force_new_register := false, destination_register: s32 = -1) -> u16 {
    if !node return 0;

    if node.line > 0 then generator.current_line = cast(u32) node.line;

    register: u16;

    if #complete node.kind == {
        case .LITERAL_NUMBER;
            literal_number := cast(*Ast_Literal_Number) node;
            index          := generator.program.constants.count;

            array_add(*generator.program.constants, .{ type = .NUMBER, number = literal_number.value });

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = register,
                imm     = cast(s32) index,
            };

            emit_instruction(generator, instruction);

            return register;

        case .LITERAL_BIGINT;
            literal_bigint := cast(*Ast_Literal_BigInt) node;
            index          := generator.program.constants.count;
            is_negative, limbs, _ := parse_string_to_big_int_limbs(literal_bigint.digits_text, allow_sign = false);

            array_add(*generator.program.constants, .{ type = .BIGINT, big_integer = allocate_big_int_standalone(is_negative, limbs) });

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = register,
                imm     = cast(s32) index,
            };

            emit_instruction(generator, instruction);

            return register;

        case .LITERAL_STRING;
            literal_string := cast(*Ast_Literal_String) node;
            index          := generator.program.constants.count;

            array_add(*generator.program.constants, .{ type = .STRING, s = copy_string(literal_string.value,, context.default_allocator) });

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = register,
                imm     = cast(s32) index,
            };

            emit_instruction(generator, instruction);

            return register;

        case .LITERAL_REGEXP;
            literal_regexp := cast(*Ast_Literal_RegExp) node;

            pattern_const_index := generator.program.constants.count;
            array_add(*generator.program.constants, .{ type = .STRING, s = copy_string(literal_regexp.pattern,, context.default_allocator) });

            flags_const_index := generator.program.constants.count;
            array_add(*generator.program.constants, .{ type = .STRING, s = copy_string(literal_regexp.flags,, context.default_allocator) });

            register := allocate_register(generator, destination_register);

            callee_register := generator.next_register;
            generator.next_register += 1;

            global_index := add_global(generator, "RegExp", is_declared = true);

            emit_instruction(generator, Instruction.{
                op_code = .LOAD_GLOBAL,
                dest    = callee_register,
                imm     = cast(s32) global_index,
            });

            first_argument_new := generator.next_register;
            generator.next_register += 2;

            emit_instruction(generator, Instruction.{
                op_code = .LOAD_CONST,
                dest    = first_argument_new,
                imm     = cast(s32) pattern_const_index,
            });

            emit_instruction(generator, Instruction.{
                op_code = .LOAD_CONST,
                dest    = first_argument_new + 1,
                imm     = cast(s32) flags_const_index,
            });

            emit_instruction(generator, Instruction.{
                op_code = .NEW_CALL,
                dest    = register,
                arg1    = callee_register,
                arg2    = 65535,
                imm     = ((cast(s32) first_argument_new) << 16) | 2,
            });

            return register;

        case .IDENTIFIER;
            identifier := cast(*Ast_Identifier) node;

            location := resolve_variable(generator, identifier.name);

            if generator.with_depth > 0 {
                register := allocate_register(generator, destination_register);
                found_flag_register := allocate_register(generator, -1);
                property_index := get_property_index(generator, identifier.name);

                emit_instruction(generator, .{
                    op_code = .WITH_LOAD,
                    dest    = register,
                    arg1    = found_flag_register,
                    imm     = cast(s32) property_index,
                });

                jump_index := generator.current_function.instructions.count;
                emit_instruction(generator, .{
                    op_code = .JUMP_IF_TRUE,
                    arg1    = found_flag_register,
                });

                instruction := Instruction.{
                    dest = register,
                };

                eval_jump_index := -1;
                if generator.in_direct_eval_scope && location.type != .LOCAL {
                    eval_found_register := allocate_register(generator, -1);
                    eval_property_index := get_property_index(generator, identifier.name);
                    max_depth: u16 = ifx location.type == .UPVALUE then cast(u16) location.level else 65535;
                    emit_instruction(generator, .{
                        op_code = .EVAL_SCOPE_LOAD,
                        dest    = register,
                        arg1    = eval_found_register,
                        arg2    = max_depth,
                        imm     = cast(s32) eval_property_index,
                    });
                    eval_jump_index = generator.current_function.instructions.count;
                    emit_instruction(generator, .{
                        op_code = .JUMP_IF_TRUE,
                        arg1    = eval_found_register,
                    });
                }

                if location.type == {
                    case .LOCAL;
                        instruction.op_code = .LOAD_LOCAL;
                        instruction.imm = cast(s32) location.index;
                    case .UPVALUE;
                        instruction.op_code = .LOAD_UPVALUE;
                        instruction.imm = (cast(s32) location.level << 16) | cast(s32) location.index;
                    case .GLOBAL;
                        instruction.op_code = .LOAD_GLOBAL;
                        instruction.imm = cast(s32) location.index;
                    case .NOT_FOUND;
                        index := add_global(generator, identifier.name, is_declared = false);
                        instruction.op_code = .LOAD_GLOBAL;
                        instruction.imm = cast(s32) index;
                }

                emit_instruction(generator, instruction);
                if eval_jump_index != -1 {
                    generator.current_function.instructions[eval_jump_index].imm = cast(s32) generator.current_function.instructions.count;
                }
                generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;

                return register;
            }

            is_in_tdz := false;
            if location.type == .LOCAL {
                for tdz_register: generator.tdz_registers {
                    if tdz_register == location.index {
                        is_in_tdz = true;
                        break;
                    }
                }
            }

            if location.type == .LOCAL && !is_in_tdz && !force_new_register && destination_register == -1 return cast(u16) location.index;

            register := allocate_register(generator, destination_register);

            eval_jump_index := -1;
            if generator.in_direct_eval_scope && location.type != .LOCAL {
                eval_found_register := allocate_register(generator, -1);
                eval_property_index := get_property_index(generator, identifier.name);
                max_depth: u16 = ifx location.type == .UPVALUE then cast(u16) location.level else 65535;
                emit_instruction(generator, .{
                    op_code = .EVAL_SCOPE_LOAD,
                    dest    = register,
                    arg1    = eval_found_register,
                    arg2    = max_depth,
                    imm     = cast(s32) eval_property_index,
                });
                eval_jump_index = generator.current_function.instructions.count;
                emit_instruction(generator, .{
                    op_code = .JUMP_IF_TRUE,
                    arg1    = eval_found_register,
                });
            }

            instruction := Instruction.{
                dest = register,
            };

            if location.type == {
                case .LOCAL;
                    instruction.op_code = .LOAD_LOCAL;
                    instruction.imm = cast(s32) location.index;
                case .UPVALUE;
                    instruction.op_code = .LOAD_UPVALUE;
                    instruction.imm = (cast(s32) location.level << 16) | cast(s32) location.index;
                case .GLOBAL;
                    instruction.op_code = .LOAD_GLOBAL;
                    instruction.imm = cast(s32) location.index;
                case .NOT_FOUND;
                    index := add_global(generator, identifier.name, is_declared = false);
                    instruction.op_code = .LOAD_GLOBAL;
                    instruction.imm = cast(s32) index;
            }

            emit_instruction(generator, instruction);
            if eval_jump_index != -1 {
                generator.current_function.instructions[eval_jump_index].imm = cast(s32) generator.current_function.instructions.count;
            }

            return register;

        case .THIS_EXPRESSION;
            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .LOAD_THIS,
                dest    = register,
            };

            emit_instruction(generator, instruction);

            return register;

        case .NEW_TARGET_EXPRESSION;
            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .LOAD_NEW_TARGET,
                dest    = register,
            };

            emit_instruction(generator, instruction);

            return register;

        case .BINARY_EXPRESSION;
            return emit_binary_expression_helper(generator, cast(*Ast_Binary_Expression) node, force_new_register, destination_register);

        case .ARRAY_LITERAL;
            return emit_array_literal_helper(generator, cast(*Ast_Array_Literal) node, destination_register);

        case .OBJECT_LITERAL;
            return emit_object_literal_helper(generator, cast(*Ast_Object_Literal) node, destination_register);

        case .MEMBER_EXPRESSION;
            return emit_member_expression_helper(generator, cast(*Ast_Member_Expression) node, destination_register);

        case .CALL_EXPRESSION;
            return emit_call_expression_helper(generator, cast(*Ast_Call_Expression) node, destination_register);

        case .NEW_EXPRESSION;
            return emit_new_expression_helper(generator, cast(*Ast_New_Expression) node, destination_register);

        case .FUNCTION_EXPRESSION;
            return emit_function_expression_helper(generator, cast(*Ast_Function_Expression) node, destination_register);

        case .ARROW_FUNCTION_EXPRESSION;
            return emit_arrow_function_expression_helper(generator, cast(*Ast_Arrow_Function_Expression) node, destination_register);

        case .TEMPLATE_LITERAL;
            return emit_template_literal_helper(generator, cast(*Ast_Template_Literal) node, destination_register);

        case .SPREAD_ELEMENT;
            return 65535;

        case .UNARY_EXPRESSION;
            return emit_unary_expression_helper(generator, cast(*Ast_Unary_Expression) node, destination_register);

        case .YIELD_EXPRESSION;
            yield_expression := cast(*Ast_Yield_Expression) node;

            argument_register: u16 = 0;
            if yield_expression.argument argument_register = emit_expression(generator, yield_expression.argument);

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .YIELD,
                dest    = register,
                arg1    = argument_register,
            };

            emit_instruction(generator, instruction);

            return register;

        case .AWAIT_EXPRESSION;
            generator.current_function.flags |= .ASYNC;
            await_expression := cast(*Ast_Yield_Expression) node;

            argument_register := emit_expression(generator, await_expression.argument);

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .AWAIT,
                dest    = register,
                arg1    = argument_register,
            };

            emit_instruction(generator, instruction);

            return register;

        case .IMPORT_EXPRESSION;
            import_expression := cast(*Ast_Import_Expression) node;

            argument_register := emit_expression(generator, import_expression.argument);

            register := allocate_register(generator, destination_register);

            instruction := Instruction.{
                op_code = .DYNAMIC_IMPORT,
                dest    = register,
                arg1    = argument_register,
            };

            emit_instruction(generator, instruction);

            return register;

        case .ASSIGNMENT_EXPRESSION;
            return emit_assignment_expression_helper(generator, cast(*Ast_Assignment_Expression) node, destination_register);

        case .PROGRAM;
        case .VARIABLE_DECLARATION;
        case .VARIABLE_DECLARATOR;
        case .EXPRESSION_STATEMENT;
        case .RETURN_STATEMENT;
        case .BLOCK_STATEMENT;
        case .THROW_STATEMENT;
        case .IF_STATEMENT;
        case .WHILE_STATEMENT;
        case .DO_WHILE_STATEMENT;
        case .WITH_STATEMENT;
        case .FOR_STATEMENT;
        case .FUNCTION_DECLARATION;
        case .IMPORT_STATEMENT;
        case .EXPORT_STATEMENT;
        case .TRY_STATEMENT;
        case .FOR_OF_STATEMENT;
        case .FOR_IN_STATEMENT;
        case .BREAK_STATEMENT;
        case .CONTINUE_STATEMENT;
        case .SWITCH_STATEMENT;
        case .CASE_CLAUSE;
        case .LABELED_STATEMENT;
            return 0;

        case .LOGICAL_EXPRESSION;
            logical_expression := cast(*Ast_Logical_Expression) node;

            register := allocate_register(generator, destination_register);

            left_register := emit_expression(generator, logical_expression.left);

            move_instruction := Instruction.{
                op_code = .MOVE,
                dest    = register,
                arg1    = left_register,
            };

            array_add(*generator.current_function.instructions, move_instruction);

            jump_instruction: Instruction;

            if logical_expression.op == "||" {
                jump_instruction.op_code = .JUMP_IF_TRUE;
            } else if logical_expression.op == "&&" {
                jump_instruction.op_code = .JUMP_IF_FALSE;
            } else {
                jump_instruction.op_code = .JUMP_IF_NOT_NULLISH;
            }

            jump_instruction.arg1 = register;

            array_add(*generator.current_function.instructions, jump_instruction);

            jump_index := generator.current_function.instructions.count - 1;

            right_register := emit_expression(generator, logical_expression.right);

            move_instruction_2 := Instruction.{
                op_code = .MOVE,
                dest    = register,
                arg1    = right_register,
            };

            array_add(*generator.current_function.instructions, move_instruction_2);

            generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;

            return register;

        case .UPDATE_EXPRESSION;
            update_expression := cast(*Ast_Update_Expression) node;
            if !update_expression.argument return 0;

            if generator.is_strict && update_expression.argument.kind == .IDENTIFIER {
                identifier := cast(*Ast_Identifier) update_expression.argument;
                if identifier.name == "eval" || identifier.name == "arguments" {
                    generator.has_error = true;
                    generator.error_message = tprint("SyntaxError: Cannot update '%' in strict mode", identifier.name);
                    return 0;
                }
            }

            if update_expression.argument.kind == .IDENTIFIER {
                identifier  := cast(*Ast_Identifier) update_expression.argument;
                local_index := get_local_index(generator, identifier.name);

                if local_index != -1 {
                    register := allocate_register(generator, destination_register);

                    if !update_expression.prefix {
                        move_instruction := Instruction.{
                            op_code = .MOVE,
                            dest    = register,
                            arg1    = cast(u16) local_index,
                        };

                        array_add(*generator.current_function.instructions, move_instruction);

                        op_instruction := Instruction.{
                            op_code = ifx update_expression.op == "++" then .INC_LOCAL else .DEC_LOCAL,
                            imm     = cast(s32) local_index,
                        };

                        array_add(*generator.current_function.instructions, op_instruction);

                        return register;
                    } else {
                        op_instruction := Instruction.{
                            op_code = ifx update_expression.op == "++" then .INC_LOCAL else .DEC_LOCAL,
                            imm     = cast(s32) local_index,
                        };

                        array_add(*generator.current_function.instructions, op_instruction);

                        move_instruction := Instruction.{
                            op_code = .MOVE,
                            dest    = register,
                            arg1    = cast(u16) local_index,
                        };

                        array_add(*generator.current_function.instructions, move_instruction);

                        return register;
                    }
                }

                value_register := emit_expression(generator, update_expression.argument);

                register := allocate_register(generator, destination_register);

                if !update_expression.prefix {
                    move_instruction := Instruction.{
                        op_code = .MOVE,
                        dest    = register,
                        arg1    = value_register,
                    };

                    array_add(*generator.current_function.instructions, move_instruction);

                    one_index := -1;

                    for generator.program.constants {
                        if it.type == .NUMBER && it.number == 1.0 {
                            one_index = it_index;
                            break;
                        }
                    }

                    if one_index == -1 {
                        one_index = generator.program.constants.count;
                        array_add(*generator.program.constants, .{type=.NUMBER, number=1.0});
                    }

                    op_instruction := Instruction.{
                        op_code = ifx update_expression.op == "++" then .ADD_CONST else .SUB_CONST,
                        dest    = value_register,
                        arg1    = value_register,
                        imm     = cast(s32) one_index,
                    };

                    array_add(*generator.current_function.instructions, op_instruction);

                    emit_store(generator, update_expression.argument, value_register);

                    return register;
                } else {
                    one_index := -1;

                    for generator.program.constants {
                        if it.type == .NUMBER && it.number == 1.0 {
                            one_index = it_index;
                            break;
                        }
                    }

                    if one_index == -1 {
                        one_index = generator.program.constants.count;
                        array_add(*generator.program.constants, .{ type=.NUMBER, number = 1.0 });
                    }

                    op_instruction := Instruction.{
                        op_code = .ADD_CONST,
                        dest    = value_register,
                        arg1    = value_register,
                        imm     = cast(s32) one_index,
                    };

                    if update_expression.op == "++" {
                        array_add(*generator.current_function.instructions, op_instruction);
                    } else {
                        one_register := generator.next_register;

                        generator.next_register += 1;

                        load_const(generator, one_register, .{type=.NUMBER, number=1.0});

                        op_instruction.op_code = .SUB;
                        op_instruction.arg2 = one_register;

                        array_add(*generator.current_function.instructions, op_instruction);
                    }

                    emit_store(generator, update_expression.argument, value_register);

                    move_instruction := Instruction.{
                        op_code = .MOVE,
                        dest    = register,
                        arg1    = value_register,
                    };

                    array_add(*generator.current_function.instructions, move_instruction);

                    return register;
                }
            }

            value_register := emit_expression(generator, update_expression.argument);

            register := allocate_register(generator, destination_register);

            if update_expression.prefix {
                move_instruction := Instruction.{
                    op_code = .MOVE,
                    dest    = register,
                    arg1    = value_register,
                };

                array_add(*generator.current_function.instructions, move_instruction);

                one_register := generator.next_register;

                generator.next_register += 1;

                load_const(generator, one_register, .{ type = .NUMBER, number = 1.0 });

                op_instruction := Instruction.{
                    op_code = ifx update_expression.op == "++" then .ADD else .SUB,
                    dest    = register,
                    arg1    = register,
                    arg2    = one_register,
                };

                array_add(*generator.current_function.instructions, op_instruction);

                emit_store(generator, update_expression.argument, register);

                return register;
            } else {
                move_instruction := Instruction.{
                    op_code = .MOVE,
                    dest    = register,
                    arg1    = value_register,
                };

                array_add(*generator.current_function.instructions, move_instruction);

                one_register := generator.next_register;

                generator.next_register += 1;

                load_const(generator, one_register, .{ type = .NUMBER, number = 1.0 });

                op_instruction := Instruction.{
                    op_code = ifx update_expression.op == "++" then .ADD else .SUB,
                    dest    = value_register,
                    arg1    = value_register,
                    arg2    = one_register,
                };

                array_add(*generator.current_function.instructions, op_instruction);

                emit_store(generator, update_expression.argument, value_register);

                return register;
            }

        case .CONDITIONAL_EXPRESSION;
            conditional_expression := cast(*Ast_Conditional_Expression) node;

            condition_register := emit_expression(generator, conditional_expression.test);

            jump_if_false_instruction := Instruction.{
                op_code = .JUMP_IF_FALSE,
                arg1    = condition_register,
            };

            jump_if_false_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, jump_if_false_instruction);

            register := allocate_register(generator, destination_register);

            consequent_register := emit_expression(generator, conditional_expression.consequent);

            move_instruction := Instruction.{
                op_code = .MOVE,
                dest    = register,
                arg1    = consequent_register,
            };

            array_add(*generator.current_function.instructions, move_instruction);

            jump_instruction := Instruction.{
                op_code = .JUMP,
            };

            jump_index := generator.current_function.instructions.count;

            array_add(*generator.current_function.instructions, jump_instruction);

            generator.current_function.instructions[jump_if_false_index].imm = cast(s32) generator.current_function.instructions.count;

            alternate_register := emit_expression(generator, conditional_expression.alternate);

            move_instruction_2 := Instruction.{
                op_code = .MOVE,
                dest    = register,
                arg1    = alternate_register,
            };

            array_add(*generator.current_function.instructions, move_instruction_2);

            generator.current_function.instructions[jump_index].imm = cast(s32) generator.current_function.instructions.count;

            return register;

        case .CLASS_EXPRESSION;
            register := allocate_register(generator, destination_register);

            emit_class_expression(generator, cast(*Ast_Class_Expression) node, register);

            return register;

        case .METHOD_DEFINITION;

        case .SUPER_EXPRESSION;
            register := allocate_register(generator, destination_register);

            emit_super_expression(generator, cast(*Ast_Super_Expression) node, register);

            return register;

        case .CLASS_DECLARATION;
        case .CLASS_BODY;
        case .EMPTY_STATEMENT;
    }

    return 0;
}

get_property_index_standalone :: (program: *Bytecode_Program, name: string) -> int {
    pointer := table_find_pointer(*program.property_names_hash, name);
    if pointer return pointer.*;

    copied_name := copy_string(name,, context.default_allocator);
    array_add(*program.property_names, copied_name);

    index := program.property_names.count - 1;
    table_set(*program.property_names_hash, copied_name, index);

    return index;
}

emit_class_declaration :: (generator: *Bytecode_Generator, node: *Ast_Class_Declaration) {
    if !node return;

    constructor_register := emit_class_common(generator, node.super_class, node.body);

    if node.identifier {
        identifier := cast(*Ast_Identifier) node.identifier;
        store_local_or_global(generator, identifier.name, constructor_register, is_declaration = true, is_const = false, is_var = false);
    }
}

emit_class_expression :: (generator: *Bytecode_Generator, node: *Ast_Class_Expression, dest_register: u16) {
    if !node return;

    constructor_register := emit_class_common(generator, node.super_class, node.body);

    move_instruction := Instruction.{
        op_code = .MOVE,
        dest    = dest_register,
        arg1    = constructor_register,
    };

    emit_instruction(generator, move_instruction);
}

emit_class_common :: (generator: *Bytecode_Generator, super_class: *Ast_Node, body: *Ast_Class_Body) -> u16 {
    constructor_method: *Ast_Method_Definition = null;

    for body.body {
        if it.method_kind == .CONSTRUCTOR {
            constructor_method = it;
            break;
        }
    }

    constructor_register: u16;

    if constructor_method {
        constructor_register = emit_expression(generator, constructor_method.value);
    } else {
        function_expression: *Ast_Function_Expression;

        {
            push_allocator(temp);

            function_expression = New(Ast_Function_Expression);

            function_expression.kind = .FUNCTION_EXPRESSION;
            function_expression.body = New(Ast_Block_Statement);
            function_expression.body.kind = .BLOCK_STATEMENT;
        }

        constructor_register = emit_expression(generator, xx function_expression);
    }

    prototype_index := get_property_index_standalone(generator.program, "prototype");

    if super_class {
        super_register := emit_expression(generator, super_class);

        set_proto_instruction := Instruction.{
            op_code = .SET_PROTOTYPE,
            dest    = constructor_register,
            arg1    = super_register,
        };

        emit_instruction(generator, set_proto_instruction);

        constructor_prototype_register := generator.next_register;

        generator.next_register += 1;

        get_onstructor_prototype := Instruction.{
            op_code = .GET_FIELD,
            dest    = constructor_prototype_register,
            arg1    = constructor_register,
            imm     = cast(s32) prototype_index,
        };

        emit_instruction(generator, get_onstructor_prototype);

        super_prototype_register := generator.next_register;

        generator.next_register += 1;

        get_super_prototype := Instruction.{
            op_code = .GET_FIELD,
            dest    = super_prototype_register,
            arg1    = super_register,
            imm     = cast(s32) prototype_index,
        };

        emit_instruction(generator, get_super_prototype);

        set_prototype_2 := Instruction.{
            op_code = .SET_PROTOTYPE,
            dest    = constructor_prototype_register,
            arg1    = super_prototype_register,
        };

        emit_instruction(generator, set_prototype_2);
    }

    for body.body {
        if it.method_kind == .CONSTRUCTOR continue;

        target_register := constructor_register;

        if !it.is_static {
            target_register = generator.next_register;

            generator.next_register += 1;

            get_constructor_prototype := Instruction.{
                op_code = .GET_FIELD,
                dest    = target_register,
                arg1    = constructor_register,
                imm     = cast(s32) prototype_index,
            };

            emit_instruction(generator, get_constructor_prototype);
        }

        if it.computed || it.key.kind != .IDENTIFIER {
            key_register    := emit_expression(generator, it.key);
            method_register := emit_expression(generator, it.value);
            emit_instruction(generator, .{
                op_code = .SET_HOME_OBJECT,
                dest    = method_register,
                arg1    = target_register,
            });

            op := Op_Code.COMPUTED_SET_METHOD;
            if it.method_kind == .GET      op = .COMPUTED_SET_METHOD_GETTER;
            else if it.method_kind == .SET op = .COMPUTED_SET_METHOD_SETTER;

            set_method := Instruction.{
                op_code = op,
                dest    = target_register,
                arg1    = key_register,
                arg2    = method_register,
            };

            emit_instruction(generator, set_method);
        } else {
            method_register := emit_expression(generator, it.value);
            emit_instruction(generator, .{
                op_code = .SET_HOME_OBJECT,
                dest    = method_register,
                arg1    = target_register,
            });
            key_identifier  := cast(*Ast_Identifier) it.key;

            prop_name := key_identifier.name;
            if it.method_kind == .GET      prop_name = tprint("%__getter__", prop_name);
            else if it.method_kind == .SET prop_name = tprint("%__setter__", prop_name);

            property_index := get_property_index_standalone(generator.program, prop_name);

            set_method := Instruction.{
                op_code = .SET_FIELD,
                dest    = target_register,
                arg1    = method_register,
                imm     = cast(s32) property_index,
            };

            emit_instruction(generator, set_method);

            attr_index := get_property_index_standalone(generator.program, make_attr_name("attr_enumerable_", key_identifier.name));
            false_register := allocate_register(generator, -1);
            load_const(generator, false_register, .{ type = .BOOLEAN, boolean = false });
            emit_instruction(generator, Instruction.{
                op_code = .SET_FIELD,
                dest    = target_register,
                arg1    = false_register,
                imm     = cast(s32) attr_index,
            });
        }
    }

    return constructor_register;
}

emit_super_expression :: (generator: *Bytecode_Generator, node: *Ast_Super_Expression, dest_register: u16) {
    load_const(generator, dest_register, .{ type = .STRING, s = "super is not implemented" });

    throw_instruction := Instruction.{
        op_code = .THROW,
        arg1    = dest_register,
    };

    emit_instruction(generator, throw_instruction);
}

emit_call_expression_helper :: (generator: *Bytecode_Generator, call_expression: *Ast_Call_Expression, destination_register: s32) -> u16 {
    has_spread := false;
    for call_expression.arguments {
        if it && it.kind == .SPREAD_ELEMENT {
            has_spread = true;
            break;
        }
    }

    this_register:   u16 = 65535;
    callee_register: u16;

    if call_expression.callee.kind == .MEMBER_EXPRESSION {
        member_expression := cast(*Ast_Member_Expression) call_expression.callee;

        if member_expression.object.kind == .SUPER_EXPRESSION {
            this_register = generator.next_register;
            generator.next_register += 1;
            emit_instruction(generator, Instruction.{
                op_code = .LOAD_THIS,
                dest    = this_register,
            });

            super_object_register := generator.next_register;
            generator.next_register += 1;
            emit_instruction(generator, Instruction.{
                op_code = .GET_PROTOTYPE,
                dest    = super_object_register,
                arg1    = this_register,
            });

            callee_register = generator.next_register;
            generator.next_register += 1;

            if member_expression.computed {
                propery_register := emit_expression(generator, member_expression.property);

                instruction := Instruction.{
                    op_code = .ARRAY_GET,
                    dest    = callee_register,
                    arg1    = super_object_register,
                    arg2    = propery_register,
                };

                emit_instruction(generator, instruction);
            } else {
                identifier := cast(*Ast_Identifier) member_expression.property;
                index      := get_property_index(generator, identifier.name);

                instruction := Instruction.{
                    op_code = .GET_FIELD,
                    dest    = callee_register,
                    arg1    = super_object_register,
                    imm     = cast(s32) index,
                };

                emit_instruction(generator, instruction);
            }
        } else {
            this_register = emit_expression(generator, member_expression.object);

            callee_register = generator.next_register;

            generator.next_register += 1;

            if member_expression.computed {
                propery_register := emit_expression(generator, member_expression.property);

                instruction := Instruction.{
                    op_code = .ARRAY_GET,
                    dest    = callee_register,
                    arg1    = this_register,
                    arg2    = propery_register,
                };

                emit_instruction(generator, instruction);
            } else {
                identifier := cast(*Ast_Identifier) member_expression.property;
                index      := get_property_index(generator, identifier.name);

                instruction := Instruction.{
                    op_code = .GET_FIELD,
                    dest    = callee_register,
                    arg1    = this_register,
                    imm     = cast(s32) index,
                };

                emit_instruction(generator, instruction);
            }
        }
    } else if call_expression.callee.kind == .FUNCTION_EXPRESSION {
        callee_register = emit_function_expression_helper(generator, cast(*Ast_Function_Expression) call_expression.callee, -1);
    } else {
        callee_register = emit_expression(generator, call_expression.callee);
    }

    register := allocate_register(generator, destination_register);

    if has_spread {
        args_array_register := generator.next_register;

        generator.next_register += 1;

        new_array_instruction := Instruction.{
            op_code = .NEW_ARRAY,
            dest    = args_array_register,
            imm     = 0,
        };

        emit_instruction(generator, new_array_instruction);

        for call_expression.arguments {
            if !it continue;

            if it.kind == .SPREAD_ELEMENT {
                spread_element  := cast(*Ast_Spread_Element) it;
                spread_register := emit_expression(generator, spread_element.argument);

                append_instruction := Instruction.{
                    op_code = .ARRAY_APPEND,
                    arg1    = args_array_register,
                    arg2    = spread_register,
                };

                emit_instruction(generator, append_instruction);
            } else {
                argument_register := emit_expression(generator, it);

                push_instruction := Instruction.{
                    op_code = .ARRAY_PUSH,
                    arg1    = args_array_register,
                    arg2    = argument_register,
                };

                emit_instruction(generator, push_instruction);
            }
        }

        call_instruction := Instruction.{
            op_code = .CALL_APPLY,
            dest    = register,
            arg1    = callee_register,
            arg2    = this_register,
            imm     = cast(s32) args_array_register,
        };

        emit_instruction(generator, call_instruction);
    } else {
        first_argument := generator.next_register;

        generator.next_register += cast(u16) call_expression.arguments.count;

        for call_expression.arguments emit_expression(generator, it, false, cast(s16) (first_argument + it_index));

        if call_expression.callee.kind == .IDENTIFIER && (cast(*Ast_Identifier) call_expression.callee).name == "eval" && !(cast(*Ast_Identifier) call_expression.callee).is_sequence_expression {
            info: Direct_Eval_Info;
            info.is_in_parameter_initializer = generator.in_parameter_initializer;
            info.is_strict = generator.is_strict;
            info.is_top_level = generator.current_function != null && (generator.current_function.flags & .TOP_LEVEL) != 0;
            info.is_arrow = generator.current_function != null && (generator.current_function.flags & .ARROW) != 0;
            info.allow_new_target = generator.allow_new_target;
            info.allow_super_property = generator.allow_super_property;
            info.allow_super_call = generator.allow_super_call;
            info.with_depth = generator.with_depth;
            info.var_env_level = ifx generator.is_direct_eval_function_code then generator.direct_eval_var_env_level + 1 else 0;

            info.parameter_names.allocator = context.default_allocator;
            info.lexical_names.allocator = context.default_allocator;
            info.local_names.allocator = context.default_allocator;
            info.local_registers.allocator = context.default_allocator;
            info.local_levels.allocator = context.default_allocator;

            for parameter_name: generator.parameter_names {
                array_add(*info.parameter_names, copy_string(parameter_name,, context.default_allocator));
            }
            if info.is_in_parameter_initializer && !info.is_arrow {
                has_arguments_name := false;
                for existing_name: info.parameter_names {
                    if existing_name == "arguments" {
                        has_arguments_name = true;
                        break;
                    }
                }
                if !has_arguments_name {
                    array_add(*info.parameter_names, copy_string("arguments",, context.default_allocator));
                }
            }

            scope := generator.current_scope;
            while scope != null && scope != generator.function_scope {
                for lexical_name: scope.variables {
                    array_add(*info.lexical_names, copy_string(lexical_name,, context.default_allocator));
                }
                scope = scope.parent;
            }

            current_generator := generator;
            scope = current_generator.current_scope;
            level: u16 = 0;
            while current_generator {
                while scope {
                    for < variable_name, variable_index: scope.variables {
                        already_added := false;
                        for existing_name: info.local_names {
                            if existing_name == variable_name {
                                already_added = true;
                                break;
                            }
                        }
                        if !already_added {
                            array_add(*info.local_names, copy_string(variable_name,, context.default_allocator));
                            array_add(*info.local_registers, cast(u16) scope.indices[variable_index]);
                            array_add(*info.local_levels, level);
                        }
                    }
                    scope = scope.parent;
                }
                scope = current_generator.captured_scope;
                current_generator = current_generator.parent;
                level += 1;
            }

            info_index := generator.program.direct_eval_infos.count;
            array_add(*generator.program.direct_eval_infos, info);

            instruction := Instruction.{
                op_code = .DIRECT_EVAL,
                dest    = register,
                arg1    = callee_register,
                arg2    = cast(u16) info_index,
                imm     = ((cast(s32) first_argument) << 16) | cast(s32) call_expression.arguments.count,
            };

            emit_instruction(generator, instruction);
        } else {
            instruction := Instruction.{
                op_code = .CALL,
                dest    = register,
                arg1    = callee_register,
                arg2    = this_register,
                imm     = ((cast(s32) first_argument) << 16) | cast(s32) call_expression.arguments.count,
            };

            emit_instruction(generator, instruction);
        }
    }

    return register;
}

emit_function_expression_helper :: (generator: *Bytecode_Generator, function_expression: *Ast_Function_Expression, destination_register: s32) -> u16 {
    new_function_scope := New(Lexical_Scope,, temp);
    new_function_scope.variables.allocator = temp;
    new_function_scope.indices.allocator = temp;
    new_function_scope.is_const.allocator = temp;
    nested_generator := Bytecode_Generator.{
        current_scope = new_function_scope,
        function_scope = new_function_scope,
        captured_scope = generator.current_scope,
        program              = generator.program,
        parent               = generator,
        next_register        = cast(u16) function_expression.parameters.count,
        locals.allocator     = temp,
        loop_stack.allocator = temp,
        parameter_names.allocator = temp,
    };
    for parameter: function_expression.parameters collect_identifiers(parameter, *nested_generator.parameter_names);
    nested_generator.in_direct_eval_scope = generator.in_direct_eval_scope || parameters_contain_direct_eval(function_expression.parameters) || node_contains_direct_eval(cast(*Ast_Node) function_expression.body);
    nested_generator.allow_new_target = true;
    nested_generator.allow_super_property = function_expression.has_home_object;
    nested_generator.allow_super_call = function_expression.is_derived_constructor;

    bytecode_function := New(Bytecode_Function);

    if function_expression.identifier {
        bytecode_function.name            = copy_string(function_expression.identifier.name);
    } else {
        bytecode_function.name            = copy_string("anonymous");
    }
    bytecode_function.arguments_count = function_expression.parameters.count;
    if function_expression.is_generator bytecode_function.flags |= .GENERATOR;
    if function_expression.is_async     bytecode_function.flags |= .ASYNC;

    is_strict_func := generator.is_strict;
    if function_expression.body && function_expression.body.kind == .BLOCK_STATEMENT {
        block := cast(*Ast_Block_Statement) function_expression.body;
        if has_strict_directive(block.body) is_strict_func = true;
    }
    nested_generator.is_strict = is_strict_func;
    if is_strict_func bytecode_function.flags |= .IS_STRICT;

            for function_expression.parameters {
                if !it continue;
                if it.kind == .SPREAD_ELEMENT {
                    spread := cast(*Ast_Spread_Element) it;
                    if spread.argument && spread.argument.kind == .IDENTIFIER {
                        identifier := cast(*Ast_Identifier) spread.argument;
                        array_add(*nested_generator.locals, identifier.name);
                        array_add(*nested_generator.function_scope.variables, identifier.name);
                        array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                        array_add(*nested_generator.function_scope.is_const, false);
                    } else {
                        array_add(*nested_generator.locals, "");
                    }
                    bytecode_function.flags |= .REST_PARAMETER;
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                } else if it.kind == .ASSIGNMENT_EXPRESSION {
                    assign_expr := cast(*Ast_Assignment_Expression) it;
                    if assign_expr.left && assign_expr.left.kind == .IDENTIFIER {
                        identifier := cast(*Ast_Identifier) assign_expr.left;
                        array_add(*nested_generator.locals, identifier.name);
                        array_add(*nested_generator.function_scope.variables, identifier.name);
                        array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                        array_add(*nested_generator.function_scope.is_const, false);
                    } else {
                        array_add(*nested_generator.locals, "");
                    }
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                } else if it.kind == .IDENTIFIER {
                    identifier := cast(*Ast_Identifier) it;
                    array_add(*nested_generator.locals, identifier.name);
                    array_add(*nested_generator.function_scope.variables, identifier.name);
                    array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                    array_add(*nested_generator.function_scope.is_const, false);
                } else {
                    array_add(*nested_generator.locals, "");
                    bytecode_function.flags |= .NON_SIMPLE_PARAMS;
                }
            }

            for function_expression.parameters {
                if !it continue;
                is_simple := false;
                if it.kind == .IDENTIFIER is_simple = true;
                else if it.kind == .ASSIGNMENT_EXPRESSION && (cast(*Ast_Assignment_Expression) it).left && (cast(*Ast_Assignment_Expression) it).left.kind == .IDENTIFIER is_simple = true;
                else if it.kind == .SPREAD_ELEMENT && (cast(*Ast_Spread_Element) it).argument && (cast(*Ast_Spread_Element) it).argument.kind == .IDENTIFIER is_simple = true;

                if !is_simple {
                    pattern_identifiers: [..] string;
                    pattern_identifiers.allocator = temp;
                    collect_identifiers(it, *pattern_identifiers);
                    for identifier_name: pattern_identifiers {
                        found := false;
                        for nested_generator.locals if it == identifier_name { found = true; break; }
                        if !found {
                            array_add(*nested_generator.locals, identifier_name);
                            array_add(*nested_generator.function_scope.variables, identifier_name);
                            array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                            array_add(*nested_generator.function_scope.is_const, false);
                        }
                    }
                }
            }

            has_arguments_param := false;
            for function_expression.parameters {
                if !it continue;
                pattern_identifiers: [..] string;
                pattern_identifiers.allocator = temp;
                collect_identifiers(it, *pattern_identifiers);
                for identifier_name: pattern_identifiers {
                    if identifier_name == "arguments" has_arguments_param = true;
                }
            }

            if !has_arguments_param {
                array_add(*nested_generator.locals, "arguments");
                array_add(*nested_generator.function_scope.variables, "arguments");
                array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                array_add(*nested_generator.function_scope.is_const, false);
                bytecode_function.arguments_register = cast(u16) (nested_generator.locals.count - 1);
                nested_generator.next_register += 1;
            }

    nested_generator.current_function = bytecode_function;

    nested_generator_ptr := New(Bytecode_Generator,, temp);
    nested_generator_ptr.* = nested_generator;
    array_add(*generator.program.deferred_functions, .{ bytecode_function, cast(*Ast_Node) function_expression, nested_generator_ptr });

    array_add(*generator.program.functions, bytecode_function);

    function_index := generator.program.functions.count - 1;

    register := allocate_register(generator, destination_register);

    instruction := Instruction.{
        op_code = .LOAD_FUNC,
        dest    = register,
        imm     = cast(s32) function_index,
    };

    emit_instruction(generator, instruction);

    return register;
}

emit_arrow_function_expression_helper :: (generator: *Bytecode_Generator, arrow_expression: *Ast_Arrow_Function_Expression, destination_register: s32) -> u16 {
    new_function_scope := New(Lexical_Scope,, temp);
    new_function_scope.variables.allocator = temp;
    new_function_scope.indices.allocator = temp;
    new_function_scope.is_const.allocator = temp;
    nested_generator := Bytecode_Generator.{
        current_scope = new_function_scope,
        function_scope = new_function_scope,
        captured_scope = generator.current_scope,
        program              = generator.program,
        parent               = generator,
        next_register        = cast(u16) arrow_expression.parameters.count,
        locals.allocator     = temp,
        loop_stack.allocator = temp,
        parameter_names.allocator = temp,
    };
    for parameter: arrow_expression.parameters collect_identifiers(parameter, *nested_generator.parameter_names);
    nested_generator.in_direct_eval_scope = generator.in_direct_eval_scope || parameters_contain_direct_eval(arrow_expression.parameters) || node_contains_direct_eval(arrow_expression.body);
    nested_generator.allow_new_target = generator.allow_new_target;
    nested_generator.allow_super_property = generator.allow_super_property;
    nested_generator.allow_super_call = generator.allow_super_call;

    bytecode_function := New(Bytecode_Function);

    bytecode_function.name            = copy_string("anonymous");
    bytecode_function.arguments_count = arrow_expression.parameters.count;
    bytecode_function.flags |= .ARROW;
    if arrow_expression.is_async bytecode_function.flags |= .ASYNC;

    is_strict_func := generator.is_strict;
    if arrow_expression.body.kind == .BLOCK_STATEMENT {
        block := cast(*Ast_Block_Statement) arrow_expression.body;
        if has_strict_directive(block.body) is_strict_func = true;
    }
    nested_generator.is_strict = is_strict_func;
    if is_strict_func bytecode_function.flags |= .IS_STRICT;

    for arrow_expression.parameters {
        if !it continue;
        if it.kind == .SPREAD_ELEMENT {
            spread_element := cast(*Ast_Spread_Element) it;
            if spread_element.argument && spread_element.argument.kind == .IDENTIFIER {
                identifier := cast(*Ast_Identifier) spread_element.argument;
                array_add(*nested_generator.locals, identifier.name);
                array_add(*nested_generator.function_scope.variables, identifier.name);
                array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                array_add(*nested_generator.function_scope.is_const, false);
            } else {
                array_add(*nested_generator.locals, "");
            }
            bytecode_function.flags |= .REST_PARAMETER;
            bytecode_function.flags |= .NON_SIMPLE_PARAMS;
        } else if it.kind == .ASSIGNMENT_EXPRESSION {
            assign_expr := cast(*Ast_Assignment_Expression) it;
            if assign_expr.left && assign_expr.left.kind == .IDENTIFIER {
                identifier := cast(*Ast_Identifier) assign_expr.left;
                array_add(*nested_generator.locals, identifier.name);
                array_add(*nested_generator.function_scope.variables, identifier.name);
                array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                array_add(*nested_generator.function_scope.is_const, false);
            } else {
                array_add(*nested_generator.locals, "");
            }
            bytecode_function.flags |= .NON_SIMPLE_PARAMS;
        } else if it.kind == .IDENTIFIER {
            identifier := cast(*Ast_Identifier) it;
            array_add(*nested_generator.locals, identifier.name);
            array_add(*nested_generator.function_scope.variables, identifier.name);
            array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
            array_add(*nested_generator.function_scope.is_const, false);
        } else {
            array_add(*nested_generator.locals, "");
            bytecode_function.flags |= .NON_SIMPLE_PARAMS;
        }
    }

    for arrow_expression.parameters {
        if !it continue;
        is_simple := false;
        if it.kind == .IDENTIFIER is_simple = true;
        else if it.kind == .ASSIGNMENT_EXPRESSION && (cast(*Ast_Assignment_Expression) it).left && (cast(*Ast_Assignment_Expression) it).left.kind == .IDENTIFIER is_simple = true;
        else if it.kind == .SPREAD_ELEMENT && (cast(*Ast_Spread_Element) it).argument && (cast(*Ast_Spread_Element) it).argument.kind == .IDENTIFIER is_simple = true;

        if !is_simple {
            pattern_identifiers: [..] string;
            pattern_identifiers.allocator = temp;
            collect_identifiers(it, *pattern_identifiers);
            for identifier_name: pattern_identifiers {
                found := false;
                for nested_generator.locals if it == identifier_name { found = true; break; }
                if !found {
                    array_add(*nested_generator.locals, identifier_name);
                    array_add(*nested_generator.function_scope.variables, identifier_name);
                    array_add(*nested_generator.function_scope.indices, nested_generator.locals.count - 1);
                    array_add(*nested_generator.function_scope.is_const, false);
                }
            }
        }
    }

    nested_generator.current_function = bytecode_function;

    nested_generator_ptr := New(Bytecode_Generator,, temp);
    nested_generator_ptr.* = nested_generator;
    array_add(*generator.program.deferred_functions, .{ bytecode_function, cast(*Ast_Node) arrow_expression, nested_generator_ptr });

    array_add(*generator.program.functions, bytecode_function);

    function_index := generator.program.functions.count - 1;

    register := allocate_register(generator, destination_register);

    instruction := Instruction.{
        op_code = .LOAD_FUNC,
        dest    = register,
        imm     = cast(s32) function_index,
    };

    emit_instruction(generator, instruction);

    return register;
}

emit_binary_expression_helper :: (generator: *Bytecode_Generator, binary_expression: *Ast_Binary_Expression, force_new_register: bool, destination_register: s32) -> u16 {
    if binary_expression.op == "&&" || binary_expression.op == "||" {
        logical_expression := New(Ast_Logical_Expression);

        logical_expression.kind  = .LOGICAL_EXPRESSION;
        logical_expression.left  = binary_expression.left;
        logical_expression.right = binary_expression.right;
        logical_expression.op    = binary_expression.op;

        return emit_expression(generator, xx logical_expression, force_new_register, destination_register);
    }

    nodes: [..] *Ast_Binary_Expression;
    current_binary := binary_expression;
    while current_binary.left.kind == .BINARY_EXPRESSION {
        left_binary := cast(*Ast_Binary_Expression) current_binary.left;
        if left_binary.op == "&&" || left_binary.op == "||" break;
        array_add(*nodes, current_binary);
        current_binary = left_binary;
    }

    left_register := emit_expression(generator, current_binary.left);

    array_add(*nodes, current_binary);

    for < node_index: 0 .. nodes.count - 1 {
        binary_node := nodes[node_index];

        current_destination_register := allocate_register(generator, ifx node_index == 0 then destination_register else -1);

        instruction := Instruction.{
            dest = current_destination_register,
            arg1 = left_register,
        };

        if (binary_node.op == "-" || binary_node.op == "+") && binary_node.right.kind == .LITERAL_NUMBER {
            literal_number := cast(*Ast_Literal_Number) binary_node.right;

            const_index := -1;

            for generator.program.constants {
                if it.type == .NUMBER && it.number == literal_number.value {
                    const_index = it_index;
                    break;
                }
            }

            if const_index == -1 {
                const_index = generator.program.constants.count;
                array_add(*generator.program.constants, .{type=.NUMBER, number=literal_number.value});
            }

            if binary_node.op == "-" instruction.op_code = .SUB_CONST;
            else                     instruction.op_code = .ADD_CONST;

            instruction.imm = cast(s32) const_index;
        } else {
            right := emit_expression(generator, binary_node.right);

            instruction.arg2 = right;

            if      binary_node.op == "+"          instruction.op_code = .ADD;
            else if binary_node.op == "-"          instruction.op_code = .SUB;
            else if binary_node.op == "*"          instruction.op_code = .MUL;
            else if binary_node.op == "/"          instruction.op_code = .DIV;
            else if binary_node.op == "%"          instruction.op_code = .MOD;
            else if binary_node.op == "=="         instruction.op_code = .EQUAL;
            else if binary_node.op == "!="         instruction.op_code = .NOT_EQUAL;
            else if binary_node.op == "<"          instruction.op_code = .LESS_THAN;
            else if binary_node.op == ">"          instruction.op_code = .GREATER_THAN;
            else if binary_node.op == "<="         instruction.op_code = .LESS_THAN_EQUAL;
            else if binary_node.op == ">="         instruction.op_code = .GREATER_THAN_EQUAL;
            else if binary_node.op == "==="        instruction.op_code = .STRICT_EQUAL;
            else if binary_node.op == "!=="        instruction.op_code = .STRICT_NOT_EQUAL;
            else if binary_node.op == "instanceof" instruction.op_code = .INSTANCEOF;
            else if binary_node.op == "in"         instruction.op_code = .IN;
            else if binary_node.op == "&"          instruction.op_code = .BITWISE_AND;
            else if binary_node.op == "|"          instruction.op_code = .BITWISE_OR;
            else if binary_node.op == "^"          instruction.op_code = .BITWISE_XOR;
            else if binary_node.op == "<<"         instruction.op_code = .LEFT_SHIFT;
            else if binary_node.op == ">>"         instruction.op_code = .RIGHT_SHIFT;
            else if binary_node.op == ">>>"        instruction.op_code = .UNSIGNED_RIGHT_SHIFT;
            else if binary_node.op == "**"         instruction.op_code = .EXPONENTIATION;
        }

        emit_instruction(generator, instruction);
        left_register = current_destination_register;
    }

    array_free(nodes);
    return left_register;
}

emit_assignment_expression_helper :: (generator: *Bytecode_Generator, assignment_expression: *Ast_Assignment_Expression, destination_register: s32 = -1) -> u16 {
    result_register: u16;

    if assignment_expression.op == "=" {
        value_register := emit_expression(generator, assignment_expression.right);

        emit_store(generator, assignment_expression.left, value_register);

        result_register = value_register;
    } else if assignment_expression.op == "+=" && assignment_expression.right.kind == .LITERAL_NUMBER {
        literal_number := cast(*Ast_Literal_Number) assignment_expression.right;

        left_register := emit_expression(generator, assignment_expression.left);

        const_index := -1;

        for generator.program.constants {
            if it.type == .NUMBER && it.number == literal_number.value {
                const_index = it_index;
                break;
            }
        }

        if const_index == -1 {
            const_index = generator.program.constants.count;
            array_add(*generator.program.constants, .{type=.NUMBER, number = literal_number.value});
        }

        op_instruction := Instruction.{
            op_code = .ADD_CONST,
            dest    = left_register,
            arg1    = left_register,
            imm     = cast(s32) const_index,
        };

        array_add(*generator.current_function.instructions, op_instruction);

        emit_store(generator, assignment_expression.left, left_register);

        result_register = left_register;
    } else if assignment_expression.op == "+=" && assignment_expression.left.kind == .IDENTIFIER && assignment_expression.right.kind == .IDENTIFIER {
        left_identifier  := cast(*Ast_Identifier) assignment_expression.left;
        right_identifier := cast(*Ast_Identifier) assignment_expression.right;

        left_index  := get_local_index(generator, left_identifier.name);
        right_index := get_local_index(generator, right_identifier.name);

        if left_index != -1 && right_index != -1 {
            op_instruction := Instruction.{
                op_code = .ADD_LOCAL_LOCAL,
                dest    = cast(u16) left_index,
                arg1    = cast(u16) right_index,
            };

            array_add(*generator.current_function.instructions, op_instruction);

            result_register = cast(u16) left_index;
        } else {
            left_register  := emit_expression(generator, assignment_expression.left);
            right_register := emit_expression(generator, assignment_expression.right);

            res_reg := generator.next_register;

            generator.next_register += 1;

            instruction := Instruction.{
                dest    = res_reg,
                arg1    = left_register,
                arg2    = right_register,
                op_code = .ADD,
            };

            emit_instruction(generator, instruction);

            emit_store(generator, assignment_expression.left, res_reg);

            result_register = res_reg;
        }
    } else if assignment_expression.op == "-=" && assignment_expression.left.kind == .IDENTIFIER && assignment_expression.right.kind == .IDENTIFIER {
        left_identifier  := cast(*Ast_Identifier) assignment_expression.left;
        right_identifier := cast(*Ast_Identifier) assignment_expression.right;

        left_index  := get_local_index(generator, left_identifier.name);
        right_index := get_local_index(generator, right_identifier.name);

        if left_index != -1 && right_index != -1 {
            op_instruction := Instruction.{
                op_code = .SUB_LOCAL_LOCAL,
                dest    = cast(u16) left_index,
                arg1    = cast(u16) right_index,
            };

            array_add(*generator.current_function.instructions, op_instruction);

            result_register = cast(u16) left_index;
        } else {
            left_register  := emit_expression(generator, assignment_expression.left);
            right_register := emit_expression(generator, assignment_expression.right);

            res_reg := generator.next_register;

            generator.next_register += 1;

            instruction := Instruction.{
                dest    = res_reg,
                arg1    = left_register,
                arg2    = right_register,
                op_code = .SUB,
            };

            emit_instruction(generator, instruction);

            emit_store(generator, assignment_expression.left, res_reg);

            result_register = res_reg;
        }
    } else {
        left_register  := emit_expression(generator, assignment_expression.left);
        right_register := emit_expression(generator, assignment_expression.right);

        res_reg := generator.next_register;

        generator.next_register += 1;

        instruction := Instruction.{
            dest = res_reg,
            arg1 = left_register,
            arg2 = right_register,
        };

        if      assignment_expression.op == "+=" instruction.op_code = .ADD;
        else if assignment_expression.op == "-=" instruction.op_code = .SUB;
        else if assignment_expression.op == "*=" instruction.op_code = .MUL;
        else if assignment_expression.op == "/=" instruction.op_code = .DIV;
        else if assignment_expression.op == "%=" instruction.op_code = .MOD;
        else if assignment_expression.op == "**=" instruction.op_code = .EXPONENTIATION;
        else if assignment_expression.op == "<<=" instruction.op_code = .LEFT_SHIFT;
        else if assignment_expression.op == ">>=" instruction.op_code = .RIGHT_SHIFT;
        else if assignment_expression.op == ">>>=" instruction.op_code = .UNSIGNED_RIGHT_SHIFT;
        else if assignment_expression.op == "&=" instruction.op_code = .BITWISE_AND;
        else if assignment_expression.op == "|=" instruction.op_code = .BITWISE_OR;
        else if assignment_expression.op == "^=" instruction.op_code = .BITWISE_XOR;

        emit_instruction(generator, instruction);

        emit_store(generator, assignment_expression.left, res_reg);

        result_register = res_reg;
    }

    if destination_register != -1 && result_register != cast(u16) destination_register {
        emit_instruction(generator, .{
            op_code = .MOVE,
            dest    = cast(u16) destination_register,
            arg1    = result_register,
        });
        return cast(u16) destination_register;
    }

    return result_register;
}

emit_object_literal_helper :: (generator: *Bytecode_Generator, object_literal: *Ast_Object_Literal, destination_register: s32) -> u16 {
    register := allocate_register(generator, destination_register);

    instruction := Instruction.{
        op_code = .NEW_OBJECT,
        dest    = register,
    };

    emit_instruction(generator, instruction);

    for object_literal.properties {
        if it.flags & .SPREAD {
            spread_element  := cast(*Ast_Spread_Element) it.value;
            spread_register := emit_expression(generator, spread_element.argument);

            spread_instruction := Instruction.{
                op_code = .OBJECT_SPREAD,
                dest    = register,
                arg1    = spread_register,
            };

            emit_instruction(generator, spread_instruction);
        } else {
            value_register := emit_expression(generator, it.value);
            if (it.flags & (.METHOD | .GETTER | .SETTER)) != 0 {
                emit_instruction(generator, .{
                    op_code = .SET_HOME_OBJECT,
                    dest    = value_register,
                    arg1    = register,
                });
            }

            is_computed := (it.flags & .COMPUTED) != 0;
            is_getter   := (it.flags & .GETTER) != 0;
            is_setter   := (it.flags & .SETTER) != 0;

            if is_computed {
                key_register := emit_expression(generator, it.key_expression);

                op := Op_Code.COMPUTED_SET;
                if is_getter      op = .COMPUTED_SET_GETTER;
                else if is_setter op = .COMPUTED_SET_SETTER;

                emit_instruction(generator, .{
                    op_code = op,
                    dest    = register,
                    arg1    = key_register,
                    arg2    = value_register,
                });
            } else {
                prop_name := it.key;
                if is_getter      prop_name = tprint("%__getter__", prop_name);
                else if is_setter prop_name = tprint("%__setter__", prop_name);

                index := get_property_index(generator, prop_name);

                set_instruction := Instruction.{
                    op_code = .SET_FIELD,
                    dest    = register,
                    arg1    = value_register,
                    imm     = cast(s32) index,
                };

                emit_instruction(generator, set_instruction);
            }
        }
    }

    return register;
}

emit_member_expression_helper :: (generator: *Bytecode_Generator, member_expression: *Ast_Member_Expression, destination_register: s32) -> u16 {
    object_register: u16;
    if member_expression.object.kind == .SUPER_EXPRESSION {
        this_reg := allocate_register(generator, -1);
        emit_instruction(generator, Instruction.{
            op_code = .LOAD_THIS,
            dest    = this_reg,
        });
        object_register = allocate_register(generator, -1);
        emit_instruction(generator, Instruction.{
            op_code = .GET_PROTOTYPE,
            dest    = object_register,
            arg1    = this_reg,
        });
    } else {
        object_register = emit_expression(generator, member_expression.object);
    }

    register := allocate_register(generator, destination_register);

    if member_expression.computed {
        property_register := emit_expression(generator, member_expression.property);

        instruction := Instruction.{
            op_code = .ARRAY_GET,
            dest    = register,
            arg1    = object_register,
            arg2    = property_register,
        };

        emit_instruction(generator, instruction);
    } else {
        identifier := cast(*Ast_Identifier) member_expression.property;
        index      := get_property_index(generator, identifier.name);

        instruction := Instruction.{
            op_code = .GET_FIELD,
            dest    = register,
            arg1    = object_register,
            imm     = cast(s32) index,
        };

        emit_instruction(generator, instruction);
    }

    return register;
}

emit_new_expression_helper :: (generator: *Bytecode_Generator, new_expression: *Ast_New_Expression, destination_register: s32) -> u16 {
    has_spread := false;
    for new_expression.arguments {
        if it && it.kind == .SPREAD_ELEMENT {
            has_spread = true;
            break;
        }
    }

    callee_register := emit_expression(generator, new_expression.callee);

    register := allocate_register(generator, destination_register);

    if has_spread {
        arguments_array_register := generator.next_register;

        generator.next_register += 1;

        new_array_instruction := Instruction.{
            op_code = .NEW_ARRAY,
            dest    = arguments_array_register,
            imm     = 0,
        };

        emit_instruction(generator, new_array_instruction);

        for new_expression.arguments {
            if !it continue;

            if it.kind == .SPREAD_ELEMENT {
                spread_element  := cast(*Ast_Spread_Element) it;
                spread_register := emit_expression(generator, spread_element.argument);

                append_instruction := Instruction.{
                    op_code = .ARRAY_APPEND,
                    arg1    = arguments_array_register,
                    arg2    = spread_register,
                };

                emit_instruction(generator, append_instruction);
            } else {
                argument_register := emit_expression(generator, it);

                push_instruction := Instruction.{
                    op_code = .ARRAY_PUSH,
                    arg1    = arguments_array_register,
                    arg2    = argument_register,
                };

                emit_instruction(generator, push_instruction);
            }
        }

        call_instruction := Instruction.{
            op_code = .NEW_CALL_APPLY,
            dest    = register,
            arg1    = callee_register,
            arg2    = arguments_array_register,
        };

        emit_instruction(generator, call_instruction);
    } else {
        first_argument_new := generator.next_register;

        generator.next_register += cast(u16) new_expression.arguments.count;

        for new_expression.arguments emit_expression(generator, it, false, cast(s16) (first_argument_new + it_index));

        instruction := Instruction.{
            op_code = .NEW_CALL,
            dest    = register,
            arg1    = callee_register,
            arg2    = 65535,
            imm     = ((cast(s32) first_argument_new) << 16) | cast(s32) new_expression.arguments.count,
        };

        emit_instruction(generator, instruction);
    }

    return register;
}

emit_array_literal_helper :: (generator: *Bytecode_Generator, array_literal: *Ast_Array_Literal, destination_register: s32) -> u16 {
    register := allocate_register(generator, destination_register);

    instruction := Instruction.{
        op_code = .NEW_ARRAY,
        dest    = register,
        imm     = 0,
    };

    emit_instruction(generator, instruction);

    for array_literal.elements {
        if !it {
            empty_reg := allocate_register(generator, -1);
            load_const(generator, empty_reg, .{ type = .EMPTY });
            emit_instruction(generator, Instruction.{
                op_code = .ARRAY_PUSH,
                arg1    = register,
                arg2    = empty_reg,
            });
            continue;
        }

        if it.kind == .SPREAD_ELEMENT {
            spread_element  := cast(*Ast_Spread_Element) it;
            spread_register := emit_expression(generator, spread_element.argument);

            spread_instruction := Instruction.{
                op_code = .ARRAY_APPEND,
                arg1    = register,
                arg2    = spread_register,
            };

            emit_instruction(generator, spread_instruction);
        } else {
            elements_register := emit_expression(generator, it);

            push_instruction := Instruction.{
                op_code = .ARRAY_PUSH,
                arg1    = register,
                arg2    = elements_register,
            };

            emit_instruction(generator, push_instruction);
        }
    }

    return register;
}

emit_template_literal_helper :: (generator: *Bytecode_Generator, template_literal: *Ast_Template_Literal, destination_register: s32 = -1) -> u16 {
    result_register: u16;

    first := true;

    for template_literal.quasis {
        if it.count > 0 || (it_index == 0 && template_literal.expressions.count > 0) || (template_literal.quasis.count == 1 && template_literal.expressions.count == 0) {
            quasi_index := generator.program.constants.count;

            array_add(*generator.program.constants, .{ type = .STRING, s = copy_string(it,, context.default_allocator) });

            quasi_reg := generator.next_register;

            generator.next_register += 1;

            quasi_instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = quasi_reg,
                imm     = cast(s32) quasi_index,
            };

            emit_instruction(generator, quasi_instruction);

            if first {
                result_register = quasi_reg;
                first           = false;
            } else {
                concat_register := generator.next_register;

                generator.next_register += 1;

                concat_instruction := Instruction.{
                    op_code = .ADD,
                    dest    = concat_register,
                    arg1    = result_register,
                    arg2    = quasi_reg,
                };

                emit_instruction(generator, concat_instruction);

                result_register = concat_register;
            }
        }

        if it_index < template_literal.expressions.count {
            expression_register := emit_expression(generator, template_literal.expressions[it_index]);

            str_reg := generator.next_register;
            generator.next_register += 1;

            to_string_instruction := Instruction.{
                op_code = .TO_STRING,
                dest    = str_reg,
                arg1    = expression_register,
            };
            emit_instruction(generator, to_string_instruction);
            expression_register = str_reg;

            if first {
                result_register = expression_register;
                first           = false;
            } else {
                concat_register := generator.next_register;

                generator.next_register += 1;

                concat_instruction := Instruction.{
                    op_code = .ADD,
                    dest    = concat_register,
                    arg1    = result_register,
                    arg2    = expression_register,
                };

                emit_instruction(generator, concat_instruction);

                result_register = concat_register;
            }
        }
    }

    if first {
        quasi_index := generator.program.constants.count;

        array_add(*generator.program.constants, .{ type = .STRING, s = "" });

        result_register = generator.next_register;

        generator.next_register += 1;

        quasi_instruction := Instruction.{
            op_code = .LOAD_CONST,
            dest    = result_register,
            imm     = cast(s32) quasi_index,
        };

        emit_instruction(generator, quasi_instruction);
    }

    if destination_register != -1 && result_register != cast(u16) destination_register {
        emit_instruction(generator, .{
            op_code = .MOVE,
            dest    = cast(u16) destination_register,
            arg1    = result_register,
        });
        return cast(u16) destination_register;
    }

    return result_register;
}

emit_unary_expression_helper :: (generator: *Bytecode_Generator, unary_expression: *Ast_Unary_Expression, destination_register: s32) -> u16 {
    register := allocate_register(generator, destination_register);
    if !unary_expression || !unary_expression.right return register;

    if unary_expression.op == "delete" {
        if unary_expression.right.kind == .MEMBER_EXPRESSION {
            member_expression := cast(*Ast_Member_Expression) unary_expression.right;
            object_register := emit_expression(generator, member_expression.object);

            if member_expression.computed {
                property_register := emit_expression(generator, member_expression.property);

                instruction := Instruction.{
                    op_code = .DELETE_PROPERTY,
                    dest    = register,
                    arg1    = object_register,
                    arg2    = property_register,
                    imm     = -1,
                };
                emit_instruction(generator, instruction);
            } else {
                identifier := cast(*Ast_Identifier) member_expression.property;
                index      := get_property_index(generator, identifier.name);

                instruction := Instruction.{
                    op_code = .DELETE_PROPERTY,
                    dest    = register,
                    arg1    = object_register,
                    imm     = cast(s32) index,
                };
                emit_instruction(generator, instruction);
            }
        } else if unary_expression.right.kind == .IDENTIFIER {
            identifier := cast(*Ast_Identifier) unary_expression.right;
            location := resolve_variable(generator, identifier.name);
            if location.type == .GLOBAL || location.type == .NOT_FOUND {
                eval_jump_index := -1;
                if generator.in_direct_eval_scope {
                    eval_deleted_register := allocate_register(generator, -1);
                    eval_property_index := get_property_index(generator, identifier.name);
                    emit_instruction(generator, .{
                        op_code = .EVAL_SCOPE_DELETE,
                        dest    = register,
                        arg1    = eval_deleted_register,
                        imm     = cast(s32) eval_property_index,
                    });
                    eval_jump_index = generator.current_function.instructions.count;
                    emit_instruction(generator, .{
                        op_code = .JUMP_IF_TRUE,
                        arg1    = eval_deleted_register,
                    });
                }

                global_index := ifx location.type == .GLOBAL then location.index else add_global(generator, identifier.name, is_declared = false);
                instruction := Instruction.{
                    op_code = .DELETE_GLOBAL,
                    dest    = register,
                    imm     = cast(s32) global_index,
                };
                emit_instruction(generator, instruction);

                if eval_jump_index != -1 {
                    generator.current_function.instructions[eval_jump_index].imm = cast(s32) generator.current_function.instructions.count;
                }
            } else {
                index := generator.program.constants.count;
                array_add(*generator.program.constants, .{ type = .BOOLEAN, boolean = false });

                instruction := Instruction.{
                    op_code = .LOAD_CONST,
                    dest    = register,
                    imm     = cast(s32) index,
                };
                emit_instruction(generator, instruction);
            }
        } else {
            emit_expression(generator, unary_expression.right);

            index := generator.program.constants.count;
            array_add(*generator.program.constants, .{ type = .BOOLEAN, boolean = true });

            instruction := Instruction.{
                op_code = .LOAD_CONST,
                dest    = register,
                imm     = cast(s32) index,
            };
            emit_instruction(generator, instruction);
        }
        return register;
    } else if unary_expression.op == "void" {
        emit_expression(generator, unary_expression.right);

        index := generator.program.constants.count;
        array_add(*generator.program.constants, .{ type = .UNDEFINED });

        instruction := Instruction.{
            op_code = .LOAD_CONST,
            dest    = register,
            imm     = cast(s32) index,
        };
        emit_instruction(generator, instruction);
        return register;
    }

    if unary_expression.op == "typeof" {
        right: u16 = 0;
        if unary_expression.right.kind == .IDENTIFIER {
            identifier := cast(*Ast_Identifier) unary_expression.right;
            location := resolve_variable(generator, identifier.name);
            if location.type == .GLOBAL || location.type == .NOT_FOUND {
                global_index := ifx location.type == .GLOBAL then location.index else add_global(generator, identifier.name, is_declared = false);
                right = allocate_register(generator, -1);
                eval_jump_index := -1;
                if generator.in_direct_eval_scope {
                    eval_found_register := allocate_register(generator, -1);
                    eval_property_index := get_property_index(generator, identifier.name);
                    emit_instruction(generator, .{
                        op_code = .EVAL_SCOPE_LOAD,
                        dest    = right,
                        arg1    = eval_found_register,
                        arg2    = 65535,
                        imm     = cast(s32) eval_property_index,
                    });
                    eval_jump_index = generator.current_function.instructions.count;
                    emit_instruction(generator, .{
                        op_code = .JUMP_IF_TRUE,
                        arg1    = eval_found_register,
                    });
                }
                load_inst := Instruction.{
                    op_code = .LOAD_GLOBAL_SAFE,
                    dest    = right,
                    imm     = cast(s32) global_index,
                };
                emit_instruction(generator, load_inst);
                if eval_jump_index != -1 {
                    generator.current_function.instructions[eval_jump_index].imm = cast(s32) generator.current_function.instructions.count;
                }
            } else {
                right = emit_expression(generator, unary_expression.right);
            }
        } else {
            right = emit_expression(generator, unary_expression.right);
        }

        instruction := Instruction.{
            op_code = .TYPEOF,
            dest    = register,
            arg1    = right,
        };
        emit_instruction(generator, instruction);
        return register;
    }

    right := emit_expression(generator, unary_expression.right);

    instruction := Instruction.{
        dest = register,
        arg1 = right,
    };

    if unary_expression.op == "!" {
        instruction.op_code = .LOGICAL_NOT;
    } else if unary_expression.op == "-" {
        instruction.op_code = .UNARY_MINUS;
    } else if unary_expression.op == "+" {
        instruction.op_code = .UNARY_PLUS;
        instruction.arg1 = right;
    }

    emit_instruction(generator, instruction);

    return register;
}
