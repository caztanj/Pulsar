#module_parameters () (TRACE_ALLOCATIONS := false, TRACE_GARBAGE_COLLECTION := false, EXTENSIONS: Extension = 0xFFFF_FFFF_FFFF_FFFF) {
    Extension :: enum_flags u64 {
        ARRAY;
        ARRAY_BUFFER;
        ATOMICS;
        BIGINT;
        BOOLEAN;
        CONSOLE;
        DATA_VIEW;
        DATE;
        DISPOSABLE_STACK;
        ERROR;
        FETCH;
        FILE;
        FINALIZATION_REGISTRY;
        FUNCTION;
        GLOBAL_THIS;
        HTTP;
        INTL;
        ITERATOR;
        JSON;
        MAP;
        MATH;
        NUMBER;
        OBJECT;
        PRINT;
        PROMISE;
        PROXY;
        REFLECT;
        REGEXP;
        ROUTER;
        SET;
        STRING;
        SYMBOL;
        TEMPORAL;
        TIMER;
        TYPED_ARRAY;
        URI;
        WEAK_MAP;
        WEAK_REF;
        WEAK_SET;
    }
};

run :: (code: string, optimize := true, permissions: Permission = 0, silence_console_output := false) -> *Vm {
    tokens: [] Token;
    ast_program: *Ast_Program;
    has_error: bool;
    error_message: string;

    original_allocator := context.allocator;
    {
        push_allocator(temp);
        has_error, error_message, tokens = tokenize(code);
        if has_error {
            push_allocator(original_allocator);
            vm := New(Vm);
            throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, error_message) });
            return vm;
        }
        ast_program = build_ast(code, tokens);
        if ast_program.has_error {
            push_allocator(original_allocator);
            vm := New(Vm);
            throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, ast_program.error_message) });
            return vm;
        }

        if optimize optimize_ast(ast_program);
    }

    bytecode := generate_bytecode(ast_program);
    if bytecode.has_error {
        vm := New(Vm);
        vm.program = bytecode;
        throw_exception(vm, Value.{ type = .STRING, s = allocate_string(vm, bytecode.error_message) });
        return vm;
    }

    if optimize optimize_bytecode(bytecode);

    vm := run_bytecode(bytecode, permissions = permissions, execute_main_function = false);
    vm.silence_console_output = silence_console_output;
    execute_main(vm, bytecode);
    collect_garbage_major(vm);

    return vm;
}

get_global :: (vm: *Vm, name: string) -> Value {
    found, index := get_global_index(vm, name);
    if !found return .{ type = .UNDEFINED };

    return vm.current_realm.globals[index];
}

set_global :: (vm: *Vm, name: string, value: Value) {
    found, index := get_global_index(vm, name);
    if !found return;

    vm.current_realm.globals[index] = value;
}

create_realm :: (vm: *Vm) -> *Realm {
    realm := New(Realm);
    realm.globals = NewArray(vm.program.globals.count, Value);
    array_add(*vm.realms, realm);

    old_realm := vm.current_realm;
    vm.current_realm = realm;
    init_common_vm_globals(vm);
    vm.current_realm = old_realm;

    return realm;
}

switch_realm :: (vm: *Vm, realm: *Realm) -> *Realm {
    old_realm := vm.current_realm;
    vm.current_realm = realm;
    return old_realm;
}

#if !(EXTENSIONS & .PRINT) {
    print :: (vm: *Vm, this: Value, arguments: [] Value) -> Value {
        return .{ type = .UNDEFINED };
    }
}

Permission :: enum_flags {
    NETWORK;
    FILESYSTEM;
}

#scope_module

#load "ast.jai";
#load "ast_rewriter.jai";
#load "big_int.jai";
#load "bytecode_generator.jai";
#load "bytecode_rewriter.jai";
#load "bytecode_runner.jai";
#load "gc.jai";
#load "object.jai";
#load "tokenizer.jai";

#if EXTENSIONS & .ARRAY                 #load "extensions/array.jai";
#if EXTENSIONS & .ARRAY_BUFFER          #load "extensions/array_buffer.jai";
#if EXTENSIONS & .ATOMICS               #load "extensions/atomics.jai";
#if EXTENSIONS & .BIGINT                #load "extensions/bigint.jai";
#if EXTENSIONS & .BOOLEAN               #load "extensions/boolean.jai";
#if EXTENSIONS & .CONSOLE               #load "extensions/console.jai";
#if EXTENSIONS & .DATA_VIEW             #load "extensions/data_view.jai";
#if EXTENSIONS & .DATE                  #load "extensions/date.jai";
#if EXTENSIONS & .DISPOSABLE_STACK      #load "extensions/disposable_stack.jai";
#if EXTENSIONS & .ERROR                 #load "extensions/error.jai";
#if EXTENSIONS & .FETCH                 #load "extensions/fetch.jai";
#if EXTENSIONS & .FILE                  #load "extensions/file.jai";
#if EXTENSIONS & .FINALIZATION_REGISTRY #load "extensions/finalization_registry.jai";
#if EXTENSIONS & .FUNCTION              #load "extensions/function.jai";
#if EXTENSIONS & .GLOBAL_THIS           #load "extensions/global_this.jai";
#if EXTENSIONS & .HTTP                  #load "extensions/http.jai";
#if EXTENSIONS & .INTL                  #load "extensions/intl.jai";
#if EXTENSIONS & .ITERATOR              #load "extensions/iterator.jai";
#if EXTENSIONS & .JSON                  #load "extensions/json.jai";
#if EXTENSIONS & .MAP                   #load "extensions/map.jai";
#if EXTENSIONS & .MATH                  #load "extensions/math.jai";
#if EXTENSIONS & .NUMBER                #load "extensions/number.jai";
#if EXTENSIONS & .OBJECT                #load "extensions/object.jai";
#if EXTENSIONS & .PRINT                 #load "extensions/print.jai";
#if EXTENSIONS & .PROMISE               #load "extensions/promise.jai";
#if EXTENSIONS & .PROXY                 #load "extensions/proxy.jai";
#if EXTENSIONS & .REFLECT               #load "extensions/reflect.jai";
#if EXTENSIONS & .REGEXP                #load "extensions/regexp.jai";
#if EXTENSIONS & .ROUTER                #load "extensions/router.jai";
#if EXTENSIONS & .SET                   #load "extensions/set.jai";
#if EXTENSIONS & .STRING                #load "extensions/string.jai";
#if EXTENSIONS & .SYMBOL                #load "extensions/symbol.jai";
#if EXTENSIONS & .TEMPORAL              #load "extensions/temporal.jai";
#if EXTENSIONS & .TIMER                 #load "extensions/timer.jai";
#if EXTENSIONS & .TYPED_ARRAY           #load "extensions/typed_array.jai";
#if EXTENSIONS & .URI                   #load "extensions/uri.jai";
#if EXTENSIONS & .WEAK_MAP              #load "extensions/weak_map.jai";
#if EXTENSIONS & .WEAK_REF              #load "extensions/weak_ref.jai";
#if EXTENSIONS & .WEAK_SET              #load "extensions/weak_set.jai";

#import "Basic";
#import "File";
#import "File_Utilities";
#import "Hash_Table";
#import "Math";
#import "Random";
#import "Socket";
#import "String";
#import "Thread";

#if EXTENSIONS & (.HTTP | .ROUTER) {
    #import,dir "../Http_Server";
}

#if EXTENSIONS & (.FETCH | .HTTP) {
    #import,dir "../Http_Client";
}

#if EXTENSIONS & .REGEXP {
    RegExp :: #import,dir "../RegExp";
}
