test_vm_basic :: () {
    test(() => {
        code := #string JS
            let x = 10;
            let y = 20;
            let z = x + y;
        JS;

        run_test(code);
        expect_global("x", .NUMBER, 10.0);
        expect_global("y", .NUMBER, 20.0);
        expect_global("z", .NUMBER, 30.0);
    });

    test(() => {
        code := #string JS
            let a = [10, 20, 30];
            let b = a[1];
        JS;

        run_test(code);
        expect_global("a", .ARRAY, null);
        a := get_global(context.vm, "a");
        expect_array_count(a, 3);
        expect_global("b", .NUMBER, 20.0);
    });

    test(() => {
        code := #string JS
            let o = {x: 10, y: 20};
            let z = o.x + o.y;
        JS;

        run_test(code);
        expect_global("o", .OBJECT, null);
        expect_global("z", .NUMBER, 30.0);
    });

    test(() => {
        code := #string JS
            let a = [1, 2, 3, 4];
            let b = a.length;
            let s = 'hello';
            let c = s.length;
            let d = [].length;
            let e = ''.length;
        JS;

        run_test(code);
        expect_global("b", .NUMBER, 4.0);
        expect_global("c", .NUMBER, 5.0);
        expect_global("d", .NUMBER, 0.0);
        expect_global("e", .NUMBER, 0.0);
    });

    test("directive prologue in Function constructor ignores middle use strict", () => {
        code := #string JS
            var functionObject = new Function("parameter", "eval('publicValue = 1;'); 'use strict'; anotherVariable = 2;");
            functionObject();
        JS;

        run_test(code);
        expect_global("publicValue", .NUMBER, 1.0);
        expect_global("anotherVariable", .NUMBER, 2.0);
    });

    test("undeclared global assignment throws ReferenceError only in strict mode", () => {
        code := #string JS
            var strictThrew = false;
            function strictFunction() {
                "use strict";
                undeclaredStrictTarget = 1;
            }
            try {
                strictFunction();
            } catch (error) {
                strictThrew = error instanceof ReferenceError;
            }
            function nonStrictFunction() {
                undeclaredNonStrictTarget = 42;
            }
            nonStrictFunction();
        JS;

        run_test(code);
        expect_global("strictThrew", .BOOLEAN, true);
        expect_global("undeclaredNonStrictTarget", .NUMBER, 42.0);
    });

    test("non-directive strings do not enable strict mode while later directives do", () => {
        code := #string JS
            function afterEmptyStatement() {
                ; 'use strict';
                return this !== undefined;
            }
            function withEscapeSequence() {
                'use\u0020strict';
                return this !== undefined;
            }
            function parenthesizedDirective() {
                ('use strict');
                return this !== undefined;
            }
            function afterOtherDirective() {
                "other directive";
                "use strict";
                return this === undefined;
            }
            var emptyResult = afterEmptyStatement.call(undefined);
            var escapeResult = withEscapeSequence.call(undefined);
            var parenthesizedResult = parenthesizedDirective.call(undefined);
            var secondDirectiveResult = afterOtherDirective.call(undefined);
        JS;

        run_test(code);
        expect_global("emptyResult", .BOOLEAN, true);
        expect_global("escapeResult", .BOOLEAN, true);
        expect_global("parenthesizedResult", .BOOLEAN, true);
        expect_global("secondDirectiveResult", .BOOLEAN, true);
    });

    test("direct eval in arrow function parameter initializer checks parameter collisions", () => {
        code := #string JS
            const oldArguments = globalThis.arguments;
            const followingFunction = (first = eval("var arguments = 'param'"), getter = () => arguments, arguments) => {};
            const precedingFunction = (arguments, first = eval("var arguments = 'param'"), getter = () => arguments) => {};
            var followingThrew = false;
            var precedingThrew = false;
            try {
                followingFunction();
            } catch (error) {
                followingThrew = error instanceof SyntaxError;
            }
            try {
                precedingFunction();
            } catch (error) {
                precedingThrew = error instanceof SyntaxError;
            }
            var globalUnchanged = globalThis.arguments === oldArguments;
        JS;

        run_test(code);
        expect_global("followingThrew", .BOOLEAN, true);
        expect_global("precedingThrew", .BOOLEAN, true);
        expect_global("globalUnchanged", .BOOLEAN, true);
    });

    test("direct eval in arrow function parameter initializer creates parameter scope binding", () => {
        code := #string JS
            const oldArguments = globalThis.arguments;
            var bodyArguments = "";
            var closureArguments = "";
            var visibleArguments = "";
            const shadowedFunction = (first = eval("var arguments = 'param'"), getter = () => arguments) => {
                var arguments = "local";
                bodyArguments = arguments;
                closureArguments = getter();
            };
            shadowedFunction();
            const unshadowedFunction = (first = eval("var arguments = 'param'"), getter = () => arguments) => {
                visibleArguments = arguments;
            };
            unshadowedFunction();
            var globalUnchanged = globalThis.arguments === oldArguments;
        JS;

        run_test(code);
        expect_global("bodyArguments", .STRING, "local");
        expect_global("closureArguments", .STRING, "param");
        expect_global("visibleArguments", .STRING, "param");
        expect_global("globalUnchanged", .BOOLEAN, true);
    });

    test("direct eval declaring arguments in function, generator, and async parameter initializers throws SyntaxError", () => {
        code := #string JS
            const oldArguments = globalThis.arguments;
            var regularThrew = false;
            var generatorThrew = false;
            var asyncRejected = false;

            function regularFunction(first = eval("var arguments = 'param'")) {}
            try {
                regularFunction();
            } catch (error) {
                regularThrew = error instanceof SyntaxError;
            }

            function* generatorFunction(first = eval("var arguments = 'param'")) {}
            try {
                generatorFunction();
            } catch (error) {
                generatorThrew = error instanceof SyntaxError;
            }

            async function asyncFunction(first = eval("var arguments = 'param'")) {}
            asyncFunction().then(
                () => {},
                (error) => {
                    asyncRejected = error instanceof SyntaxError;
                }
            );

            var globalUnchanged = globalThis.arguments === oldArguments;
        JS;

        run_test(code);
        run_microtasks(context.vm);
        expect_global("regularThrew", .BOOLEAN, true);
        expect_global("generatorThrew", .BOOLEAN, true);
        expect_global("asyncRejected", .BOOLEAN, true);
        expect_global("globalUnchanged", .BOOLEAN, true);
    });

    test("eval tracks completion values for empty and control flow statements", () => {
        code := #string JS
            var doWhileResult = eval("do ; while(false)");
            var whileResult = eval("while(false);");
            var forResult = eval("for(false;false;false);");
            var ifResult = eval("if (false) ;");
            var switchResult = eval("switch(1){}");
            var varResult = eval("var declaredValue = 1");
            var blockResult = eval("{}");
            var emptyResult = eval(";");
            var priorValueResult = eval("1; var anotherDeclaredValue = 2;");
            var finallyResult = eval("try { 1; } finally { 2; }");
            var indirectDoWhileResult = (0, eval)("do ; while(false)");
        JS;

        run_test(code);
        expect_global("doWhileResult", .UNDEFINED, null);
        expect_global("whileResult", .UNDEFINED, null);
        expect_global("forResult", .UNDEFINED, null);
        expect_global("ifResult", .UNDEFINED, null);
        expect_global("switchResult", .UNDEFINED, null);
        expect_global("varResult", .UNDEFINED, null);
        expect_global("blockResult", .UNDEFINED, null);
        expect_global("emptyResult", .UNDEFINED, null);
        expect_global("priorValueResult", .NUMBER, 1.0);
        expect_global("finallyResult", .NUMBER, 1.0);
        expect_global("indirectDoWhileResult", .UNDEFINED, null);
    });

    test("eval and Function constructor reject import and export declarations", () => {
        code := #string JS
            var directExportThrew = false;
            var directImportThrew = false;
            var indirectExportThrew = false;
            var indirectImportThrew = false;
            var functionExportThrew = false;

            try {
                eval('export default null;');
            } catch (error) {
                directExportThrew = error instanceof SyntaxError;
            }
            try {
                eval('import value from "./file.js";');
            } catch (error) {
                directImportThrew = error instanceof SyntaxError;
            }
            try {
                (0, eval)('export default null;');
            } catch (error) {
                indirectExportThrew = error instanceof SyntaxError;
            }
            try {
                (0, eval)('import value from "./file.js";');
            } catch (error) {
                indirectImportThrew = error instanceof SyntaxError;
            }
            try {
                new Function('export default null;');
            } catch (error) {
                functionExportThrew = error instanceof SyntaxError;
            }
        JS;

        run_test(code);
        expect_global("directExportThrew", .BOOLEAN, true);
        expect_global("directImportThrew", .BOOLEAN, true);
        expect_global("indirectExportThrew", .BOOLEAN, true);
        expect_global("indirectImportThrew", .BOOLEAN, true);
        expect_global("functionExportThrew", .BOOLEAN, true);
    });

    test("nested direct eval and with-block direct eval resolve enclosing scopes", () => {
        code := #string JS
            var sharedName = "global";
            var nestedDirectResult = false;
            var withDirectResult = false;
            var nestedIndirectResult = false;
            var withIndirectResult = false;

            function testNestedDirect() {
                var sharedName = "local";
                nestedDirectResult = eval("var sharedName = 'updated'; eval(\"'updated' === sharedName\");");
            }
            testNestedDirect();

            function testWithDirect() {
                var target = { sharedName: "withObject" };
                var sharedName = "local";
                with (target) {
                    withDirectResult = eval("'withObject' === sharedName");
                }
            }
            testWithDirect();

            function testNestedIndirect() {
                var sharedName = "local";
                nestedIndirectResult = eval("var indirectEval = eval; var sharedName = 'updated'; indirectEval(\"'global' === sharedName\");");
            }
            testNestedIndirect();

            function testWithIndirect() {
                var target = { sharedName: "withObject" };
                var indirectEval = eval;
                var sharedName = "local";
                with (target) {
                    withIndirectResult = indirectEval("'global' === sharedName");
                }
            }
            testWithIndirect();
        JS;

        run_test(code);
        expect_global("nestedDirectResult", .BOOLEAN, true);
        expect_global("withDirectResult", .BOOLEAN, true);
        expect_global("nestedIndirectResult", .BOOLEAN, true);
        expect_global("withIndirectResult", .BOOLEAN, true);
    });

    test("eval isolates lexical environments, inherits outer bindings, and enforces TDZ", () => {
        code := #string JS
            class outerClass {}
            const outerConst = null;
            let outerLet = "outside";

            eval("class outerClass {}");
            eval("const outerConst = null;");
            eval("let outerLet = 1;");
            eval("class directClass {}");
            eval("const directConst = null;");
            eval("let directLet = 2;");
            (0, eval)("class indirectClass {}");
            (0, eval)("const indirectConst = null;");
            (0, eval)("let indirectLet = 3;");

            var leakedDirectClass = typeof directClass !== "undefined";
            var leakedDirectConst = typeof directConst !== "undefined";
            var leakedDirectLet = typeof directLet !== "undefined";
            var leakedIndirectClass = typeof indirectClass !== "undefined";
            var leakedIndirectConst = typeof indirectConst !== "undefined";
            var leakedIndirectLet = typeof indirectLet !== "undefined";

            var directHeritage = "";
            var indirectHeritage = "";
            {
                let outerLet = "inside";
                directHeritage = eval("outerLet;");
                indirectHeritage = (0, eval)("outerLet;");
            }

            var directClassTdz = false;
            var directConstTdz = false;
            var directLetTdz = false;
            var indirectClassTdz = false;
            var indirectConstTdz = false;
            var indirectLetTdz = false;

            try { eval("typeof innerClass; class innerClass {}"); } catch (error) { directClassTdz = error instanceof ReferenceError; }
            try { eval("typeof innerConst; const innerConst = null;"); } catch (error) { directConstTdz = error instanceof ReferenceError; }
            try { eval("typeof innerLet; let innerLet;"); } catch (error) { directLetTdz = error instanceof ReferenceError; }
            try { (0, eval)("typeof innerClass; class innerClass {}"); } catch (error) { indirectClassTdz = error instanceof ReferenceError; }
            try { (0, eval)("typeof innerConst; const innerConst = null;"); } catch (error) { indirectConstTdz = error instanceof ReferenceError; }
            try { (0, eval)("typeof innerLet; let innerLet;"); } catch (error) { indirectLetTdz = error instanceof ReferenceError; }
        JS;

        run_test(code);
        expect_global("leakedDirectClass", .BOOLEAN, false);
        expect_global("leakedDirectConst", .BOOLEAN, false);
        expect_global("leakedDirectLet", .BOOLEAN, false);
        expect_global("leakedIndirectClass", .BOOLEAN, false);
        expect_global("leakedIndirectConst", .BOOLEAN, false);
        expect_global("leakedIndirectLet", .BOOLEAN, false);
        expect_global("directHeritage", .STRING, "inside");
        expect_global("indirectHeritage", .STRING, "outside");
        expect_global("directClassTdz", .BOOLEAN, true);
        expect_global("directConstTdz", .BOOLEAN, true);
        expect_global("directLetTdz", .BOOLEAN, true);
        expect_global("indirectClassTdz", .BOOLEAN, true);
        expect_global("indirectConstTdz", .BOOLEAN, true);
        expect_global("indirectLetTdz", .BOOLEAN, true);
    });

    test("new.target works in functions, arrows, and direct eval and rejects invalid contexts", () => {
        code := #string JS
            var directTarget = null;
            var evalTarget = null;
            var arrowTarget = null;
            var TargetFunction = function() {
                directTarget = new.target;
                evalTarget = eval("new.target;");
                var getArrowTarget = () => new.target;
                arrowTarget = getArrowTarget();
            };

            TargetFunction();
            var regularDirectUndefined = directTarget === undefined;
            var regularEvalUndefined = evalTarget === undefined;
            var regularArrowUndefined = arrowTarget === undefined;

            new TargetFunction();
            var constructDirectMatch = directTarget === TargetFunction;
            var constructEvalMatch = evalTarget === TargetFunction;
            var constructArrowMatch = arrowTarget === TargetFunction;

            var globalEvalThrew = false;
            var arrowEvalThrew = false;
            var indirectEvalThrew = false;

            try {
                eval("new.target;");
            } catch (error) {
                globalEvalThrew = error instanceof SyntaxError;
            }

            try {
                var topArrow = () => eval("new.target;");
                topArrow();
            } catch (error) {
                arrowEvalThrew = error instanceof SyntaxError;
            }

            try {
                (function() {
                    (0, eval)("new.target;");
                })();
            } catch (error) {
                indirectEvalThrew = error instanceof SyntaxError;
            }
        JS;

        run_test(code);
        expect_global("regularDirectUndefined", .BOOLEAN, true);
        expect_global("regularEvalUndefined", .BOOLEAN, true);
        expect_global("regularArrowUndefined", .BOOLEAN, true);
        expect_global("constructDirectMatch", .BOOLEAN, true);
        expect_global("constructEvalMatch", .BOOLEAN, true);
        expect_global("constructArrowMatch", .BOOLEAN, true);
        expect_global("globalEvalThrew", .BOOLEAN, true);
        expect_global("arrowEvalThrew", .BOOLEAN, true);
        expect_global("indirectEvalThrew", .BOOLEAN, true);
    });

    test("eval validates global function and var definability before instantiation", () => {
        code := #string JS
            var directFunctionThrew = false;
            var directGeneratorThrew = false;
            var indirectFunctionThrew = false;
            var indirectGeneratorThrew = false;
            var blockedVarDirectThrew = false;
            var blockedVarIndirectThrew = false;

            try { eval("function NaN(){}"); } catch (error) { directFunctionThrew = error instanceof TypeError; }
            try { eval("function* NaN(){}"); } catch (error) { directGeneratorThrew = error instanceof TypeError; }
            try { (0, eval)("function NaN(){}"); } catch (error) { indirectFunctionThrew = error instanceof TypeError; }
            try { (0, eval)("function* NaN(){}"); } catch (error) { indirectGeneratorThrew = error instanceof TypeError; }

            try { eval("function shouldNotExistA(){} function NaN(){}"); } catch (error) {}
            try { eval("var shouldNotExistB; function NaN(){}"); } catch (error) {}

            var descriptorAUndefined = Object.getOwnPropertyDescriptor(globalThis, "shouldNotExistA") === undefined;
            var descriptorBUndefined = Object.getOwnPropertyDescriptor(globalThis, "shouldNotExistB") === undefined;

            Object.preventExtensions(globalThis);
            var globalIsNonExtensible = !Object.isExtensible(globalThis);
            try { eval("var blockedGlobalVar;"); } catch (error) { blockedVarDirectThrew = error instanceof TypeError; }
            try { (0, eval)("var blockedGlobalVar;"); } catch (error) { blockedVarIndirectThrew = error instanceof TypeError; }
        JS;

        run_test(code);
        expect_global("directFunctionThrew", .BOOLEAN, true);
        expect_global("directGeneratorThrew", .BOOLEAN, true);
        expect_global("indirectFunctionThrew", .BOOLEAN, true);
        expect_global("indirectGeneratorThrew", .BOOLEAN, true);
        expect_global("descriptorAUndefined", .BOOLEAN, true);
        expect_global("descriptorBUndefined", .BOOLEAN, true);
        expect_global("globalIsNonExtensible", .BOOLEAN, true);
        expect_global("blockedVarDirectThrew", .BOOLEAN, true);
        expect_global("blockedVarIndirectThrew", .BOOLEAN, true);
    });

    test("eval rejects illegal return statements and truncated control statements", () => {
        code := #string JS
            var globalReturnThrew = false;
            var arrowReturnThrew = false;
            var functionReturnThrew = false;
            var indirectReturnThrew = false;
            var directForThrew = false;
            var indirectForThrew = false;

            try { eval("return;"); } catch (error) { globalReturnThrew = error instanceof SyntaxError; }
            try { (() => eval("return;"))(); } catch (error) { arrowReturnThrew = error instanceof SyntaxError; }
            try { (function() { eval("return;"); })(); } catch (error) { functionReturnThrew = error instanceof SyntaxError; }
            try { (0, eval)("return;"); } catch (error) { indirectReturnThrew = error instanceof SyntaxError; }
            try { eval("for(;false;)"); } catch (error) { directForThrew = error instanceof SyntaxError; }
            try { (0, eval)("for(;false;)"); } catch (error) { indirectForThrew = error instanceof SyntaxError; }
        JS;

        run_test(code);
        expect_global("globalReturnThrew", .BOOLEAN, true);
        expect_global("arrowReturnThrew", .BOOLEAN, true);
        expect_global("functionReturnThrew", .BOOLEAN, true);
        expect_global("indirectReturnThrew", .BOOLEAN, true);
        expect_global("directForThrew", .BOOLEAN, true);
        expect_global("indirectForThrew", .BOOLEAN, true);
    });

    test("eval enforces super context rules and inherits home object", () => {
        code := #string JS
            var globalSuperCallThrew = false;
            var globalSuperPropertyThrew = false;
            var arrowSuperCallThrew = false;
            var arrowSuperPropertyThrew = false;
            var functionSuperCallThrew = false;
            var functionSuperPropertyThrew = false;
            var indirectSuperCallThrew = false;
            var indirectSuperPropertyThrew = false;
            var methodSuperCallThrew = false;
            var evaluated = false;

            try { eval("super(evaluated = true);"); } catch (error) { globalSuperCallThrew = error instanceof SyntaxError; }
            try { eval("super.property;"); } catch (error) { globalSuperPropertyThrew = error instanceof SyntaxError; }
            try { (() => eval("super(evaluated = true);"))(); } catch (error) { arrowSuperCallThrew = error instanceof SyntaxError; }
            try { (() => eval("super.property;"))(); } catch (error) { arrowSuperPropertyThrew = error instanceof SyntaxError; }
            try { (function() { eval("super(evaluated = true);"); })(); } catch (error) { functionSuperCallThrew = error instanceof SyntaxError; }
            try { (function() { eval("super.property;"); })(); } catch (error) { functionSuperPropertyThrew = error instanceof SyntaxError; }
            try { (0, eval)("super(evaluated = true);"); } catch (error) { indirectSuperCallThrew = error instanceof SyntaxError; }
            try { (0, eval)("super.property;"); } catch (error) { indirectSuperPropertyThrew = error instanceof SyntaxError; }

            var target = {
                readSuper() {
                    return eval("super.value;");
                },
                callSuper() {
                    eval("super(evaluated = true);");
                },
            };

            try { target.callSuper(); } catch (error) { methodSuperCallThrew = error instanceof SyntaxError; }

            var beforePrototypeIsUndefined = target.readSuper() === undefined;
            Object.setPrototypeOf(target, { value: 262 });
            var afterPrototype = target.readSuper();
        JS;

        run_test(code);
        expect_global("globalSuperCallThrew", .BOOLEAN, true);
        expect_global("globalSuperPropertyThrew", .BOOLEAN, true);
        expect_global("arrowSuperCallThrew", .BOOLEAN, true);
        expect_global("arrowSuperPropertyThrew", .BOOLEAN, true);
        expect_global("functionSuperCallThrew", .BOOLEAN, true);
        expect_global("functionSuperPropertyThrew", .BOOLEAN, true);
        expect_global("indirectSuperCallThrew", .BOOLEAN, true);
        expect_global("indirectSuperPropertyThrew", .BOOLEAN, true);
        expect_global("methodSuperCallThrew", .BOOLEAN, true);
        expect_global("evaluated", .BOOLEAN, false);
        expect_global("beforePrototypeIsUndefined", .BOOLEAN, true);
        expect_global("afterPrototype", .NUMBER, 262.0);
    });

    test("eval manages global property descriptors, lexical collisions, and deletable local bindings", () => {
        code := #string JS
            var existingGlobal = 23;
            let lexicalGlobal = 99;
            eval("var existingGlobal = 45;");
            var existingDescriptor = Object.getOwnPropertyDescriptor(globalThis, "existingGlobal");
            var existingPreserved = existingDescriptor.value === 45 && existingDescriptor.writable === true && existingDescriptor.enumerable === true && existingDescriptor.configurable === false;

            eval("function directFunction() { return 11; }");
            var directFunctionDescriptor = Object.getOwnPropertyDescriptor(globalThis, "directFunction");
            var directFunctionValid = directFunctionDescriptor.writable === true && directFunctionDescriptor.enumerable === true && directFunctionDescriptor.configurable === true && globalThis.propertyIsEnumerable("directFunction");

            (0, eval)("function indirectFunction() { return 22; }");
            var indirectFunctionDescriptor = Object.getOwnPropertyDescriptor(globalThis, "indirectFunction");
            var indirectFunctionValid = indirectFunctionDescriptor.writable === true && indirectFunctionDescriptor.enumerable === true && indirectFunctionDescriptor.configurable === true;

            eval("var directVar = 33;");
            var directVarDescriptor = Object.getOwnPropertyDescriptor(globalThis, "directVar");
            var directVarValid = directVarDescriptor.writable === true && directVarDescriptor.enumerable === true && directVarDescriptor.configurable === true;

            var foundDirectFunctionInForIn = false;
            var foundDirectVarInForIn = false;
            for (var key in globalThis) {
                if (key === "directFunction") foundDirectFunctionInForIn = true;
                if (key === "directVar") foundDirectVarInForIn = true;
            }

            Object.defineProperty(globalThis, "configurableTarget", { enumerable: false, writable: false, configurable: true });
            eval("function configurableTarget() { return 44; }");
            var configurableDescriptor = Object.getOwnPropertyDescriptor(globalThis, "configurableTarget");
            var configurableUpdated = configurableDescriptor.writable === true && configurableDescriptor.enumerable === true && configurableDescriptor.configurable === true;

            Object.defineProperty(globalThis, "nonConfigurableTarget", { enumerable: true, writable: true, configurable: false });
            eval("function nonConfigurableTarget() { return 55; }");
            var nonConfigurableDescriptor = Object.getOwnPropertyDescriptor(globalThis, "nonConfigurableTarget");
            var nonConfigurablePreserved = nonConfigurableDescriptor.writable === true && nonConfigurableDescriptor.enumerable === true && nonConfigurableDescriptor.configurable === false;

            var directLexicalCollisionThrew = false;
            var indirectLexicalCollisionThrew = false;
            var strictLexicalSucceeded = false;
            try { eval("var lexicalGlobal;"); } catch (error) { directLexicalCollisionThrew = error instanceof SyntaxError; }
            try { (0, eval)("var lexicalGlobal;"); } catch (error) { indirectLexicalCollisionThrew = error instanceof SyntaxError; }
            try { eval("'use strict'; var lexicalGlobal = 1;"); strictLexicalSucceeded = true; } catch (error) {}

            var deletedLocalVar = false;
            var deletedLocalVarMissing = false;
            var deletedLocalFunction = false;
            var deletedLocalFunctionMissing = false;
            (function() {
                eval("var localEvalVar = 1; deletedLocalVar = delete localEvalVar; try { localEvalVar; } catch (error) { deletedLocalVarMissing = error instanceof ReferenceError; }");
                eval("function localEvalFunction() { return 2; } deletedLocalFunction = delete localEvalFunction; try { localEvalFunction; } catch (error) { deletedLocalFunctionMissing = error instanceof ReferenceError; }");
            })();
        JS;

        run_test(code);
        expect_global("existingPreserved", .BOOLEAN, true);
        expect_global("directFunctionValid", .BOOLEAN, true);
        expect_global("indirectFunctionValid", .BOOLEAN, true);
        expect_global("directVarValid", .BOOLEAN, true);
        expect_global("foundDirectFunctionInForIn", .BOOLEAN, true);
        expect_global("foundDirectVarInForIn", .BOOLEAN, true);
        expect_global("configurableUpdated", .BOOLEAN, true);
        expect_global("nonConfigurablePreserved", .BOOLEAN, true);
        expect_global("directLexicalCollisionThrew", .BOOLEAN, true);
        expect_global("indirectLexicalCollisionThrew", .BOOLEAN, true);
        expect_global("strictLexicalSucceeded", .BOOLEAN, true);
        expect_global("deletedLocalVar", .BOOLEAN, true);
        expect_global("deletedLocalVarMissing", .BOOLEAN, true);
        expect_global("deletedLocalFunction", .BOOLEAN, true);
        expect_global("deletedLocalFunctionMissing", .BOOLEAN, true);
    });

    test("supports arbitrary-precision BigInt arithmetic, bitwise operations, and string conversion", () => {
        code := #string JS
            var positiveString = 123456789000000000000000n + "";
            var negativeString = "" + -123456789000000000000000n;
            var hexSumMatches = (0xFEDCBA9876543210n + 0xFEDCBA9876543210n) === 0x1FDB97530ECA86420n;
            var differenceMatches = (100000000000000000000000n - 123456789000000000000000n) === -23456789000000000000000n;
            var productMatches = (100000000000000000000n * 100000000000000000000n) === 10000000000000000000000000000000000000000n;
            var quotientMatches = (10000000000000000000000000000000000000000n / 100000000000000000000n) === 100000000000000000000n;
            var remainderMatches = (123456789000000000000007n % 100000000000000000000000n) === 23456789000000000000007n;
            var powerMatches = (2n ** 100n) === 1267650600228229401496703205376n;
            var bitwiseMatches = (((1n << 80n) | 5n) >> 1n) === ((1n << 79n) | 2n);
            var negativeShiftMatches = (-5n >> 1n) === -3n;
            var bitwiseAndOrXorMatches = ((0xFFFFFFFFFFFFFFFF00n & 0xFFFFFFFFFFFFFFFF0Fn) === 0xFFFFFFFFFFFFFFFF00n) && ((0x1n << 70n) ^ (0x1n << 70n)) === 0n;
            var hexToString = 0x1FDB97530ECA86420n.toString(16);
            var fromFloatMatches = BigInt(1e20) === 100000000000000000000n;
            var compareWithNumber = (100000000000000000000n == 1e20) && (100000000000000000001n > 1e20);
        JS;

        run_test(code);
        expect_global("positiveString", .STRING, "123456789000000000000000");
        expect_global("negativeString", .STRING, "-123456789000000000000000");
        expect_global("hexSumMatches", .BOOLEAN, true);
        expect_global("differenceMatches", .BOOLEAN, true);
        expect_global("productMatches", .BOOLEAN, true);
        expect_global("quotientMatches", .BOOLEAN, true);
        expect_global("remainderMatches", .BOOLEAN, true);
        expect_global("powerMatches", .BOOLEAN, true);
        expect_global("bitwiseMatches", .BOOLEAN, true);
        expect_global("negativeShiftMatches", .BOOLEAN, true);
        expect_global("bitwiseAndOrXorMatches", .BOOLEAN, true);
        expect_global("hexToString", .STRING, "1fdb97530eca86420");
        expect_global("fromFloatMatches", .BOOLEAN, true);
        expect_global("compareWithNumber", .BOOLEAN, true);
    });

    test("throws TypeError when converting Symbol to string via ToString", () => {
        code := #string JS
            var leftConcatThrew = false;
            var rightConcatThrew = false;
            var leftPrimitiveThrew = false;
            var rightPrimitiveThrew = false;
            var templateThrew = false;
            var newStringThrew = false;
            var box = {
                [Symbol.toPrimitive]() {
                    return Symbol("box");
                }
            };

            try { "" + Symbol("a"); } catch (error) { leftConcatThrew = error instanceof TypeError; }
            try { Symbol("a") + ""; } catch (error) { rightConcatThrew = error instanceof TypeError; }
            try { "" + box; } catch (error) { rightPrimitiveThrew = error instanceof TypeError; }
            try { box + ""; } catch (error) { leftPrimitiveThrew = error instanceof TypeError; }
            try { `${Symbol("c")}`; } catch (error) { templateThrew = error instanceof TypeError; }
            try { new String(Symbol("d")); } catch (error) { newStringThrew = error instanceof TypeError; }

            var formattedSymbol = String(Symbol("e"));
        JS;

        run_test(code);
        expect_global("leftConcatThrew", .BOOLEAN, true);
        expect_global("rightConcatThrew", .BOOLEAN, true);
        expect_global("leftPrimitiveThrew", .BOOLEAN, true);
        expect_global("rightPrimitiveThrew", .BOOLEAN, true);
        expect_global("templateThrew", .BOOLEAN, true);
        expect_global("newStringThrew", .BOOLEAN, true);
        expect_global("formattedSymbol", .STRING, "Symbol(e)");
    });

    test("spreads iterables via iterator protocol and copies own enumerable data properties", () => {
        code := #string JS
            var generatorThrew = false;
            try {
                [0, ...function*() { throw new Error("boom"); }()];
            } catch (error) {
                generatorThrew = error.message === "boom";
            }

            function* yieldValues() {
                yield 1;
                yield 2;
            }
            var yielded = [0, ...yieldValues()];
            var yieldedValid = yielded.length === 3 && yielded[0] === 0 && yielded[1] === 1 && yielded[2] === 2;

            var customIterable = {};
            customIterable[Symbol.iterator] = function() {
                var count = 0;
                return {
                    next: function() {
                        count += 1;
                        return { done: count === 3, value: count * 10 };
                    }
                };
            };
            var customSpread = [1, ...customIterable];
            var customSpreadValid = customSpread.length === 3 && customSpread[0] === 1 && customSpread[1] === 10 && customSpread[2] === 20;

            var nullIterator = {};
            Object.defineProperty(nullIterator, Symbol.iterator, { get: function() { return null; } });
            var nullIteratorThrew = false;
            try { [0, ...nullIterator]; } catch (error) { nullIteratorThrew = error instanceof TypeError; }

            var getterThrowIterator = {};
            Object.defineProperty(getterThrowIterator, Symbol.iterator, { get: function() { throw new RangeError("getter"); } });
            var getterIteratorThrew = false;
            try { [0, ...getterThrowIterator]; } catch (error) { getterIteratorThrew = error instanceof RangeError; }

            var stepThrowIterator = {};
            stepThrowIterator[Symbol.iterator] = function() { return { next: function() { throw new RangeError("step"); } }; };
            var stepIteratorThrew = false;
            try { [0, ...stepThrowIterator]; } catch (error) { stepIteratorThrew = error instanceof RangeError; }

            var valueThrowIterator = {};
            var poisoned = Object.defineProperty({}, "value", { get: function() { throw new RangeError("value"); } });
            valueThrowIterator[Symbol.iterator] = function() { return { next: function() { return poisoned; } }; };
            var valueIteratorThrew = false;
            try { [0, ...valueThrowIterator]; } catch (error) { valueIteratorThrew = error instanceof RangeError; }

            var undefinedAndHole = [undefined, , 2];
            var spreadUndefined = [...undefinedAndHole];
            var undefinedPreserved = spreadUndefined.length === 3 && spreadUndefined[0] === undefined && spreadUndefined[1] === undefined && spreadUndefined[2] === 2;

            var callOrder = [];
            var customSymbol = Symbol("sym");
            var orderedSource = { get z() { callOrder.push("z"); return 1; }, get a() { callOrder.push("a"); return 2; } };
            Object.defineProperty(orderedSource, 1, { get: function() { callOrder.push(1); return 3; }, enumerable: true });
            Object.defineProperty(orderedSource, customSymbol, { get: function() { callOrder.push("sym"); return 4; }, enumerable: true });
            Object.defineProperty(orderedSource, "hidden", { value: 5, enumerable: false });
            Object.defineProperty(orderedSource, "frozen", { value: 6, enumerable: true, writable: false, configurable: true });
            orderedSource.emptyValue = undefined;
            var copied = { ...orderedSource };
            var orderValid = callOrder.length === 4 && callOrder[0] === 1 && callOrder[1] === "z" && callOrder[2] === "a" && callOrder[3] === "sym";
            var hiddenSkipped = !copied.hasOwnProperty("hidden");
            var undefinedCopied = copied.hasOwnProperty("emptyValue") && copied.emptyValue === undefined;
            var frozenDescriptor = Object.getOwnPropertyDescriptor(copied, "frozen");
            var frozenIsWritable = frozenDescriptor.writable === true && frozenDescriptor.enumerable === true && frozenDescriptor.configurable === true;
            var getterDescriptor = Object.getOwnPropertyDescriptor(copied, "z");
            var getterBecameData = getterDescriptor.value === 1 && getterDescriptor.writable === true && getterDescriptor.enumerable === true && getterDescriptor.configurable === true;

            var keyGetterCalled = false;
            var keySource = { get k() { keyGetterCalled = true; return 1; }, u: undefined };
            var keysLengthValid = Object.keys(keySource).length === 2 && !keyGetterCalled;
        JS;

        run_test(code);
        expect_global("generatorThrew", .BOOLEAN, true);
        expect_global("yieldedValid", .BOOLEAN, true);
        expect_global("customSpreadValid", .BOOLEAN, true);
        expect_global("nullIteratorThrew", .BOOLEAN, true);
        expect_global("getterIteratorThrew", .BOOLEAN, true);
        expect_global("stepIteratorThrew", .BOOLEAN, true);
        expect_global("valueIteratorThrew", .BOOLEAN, true);
        expect_global("undefinedPreserved", .BOOLEAN, true);
        expect_global("orderValid", .BOOLEAN, true);
        expect_global("hiddenSkipped", .BOOLEAN, true);
        expect_global("undefinedCopied", .BOOLEAN, true);
        expect_global("frozenIsWritable", .BOOLEAN, true);
        expect_global("getterBecameData", .BOOLEAN, true);
        expect_global("keysLengthValid", .BOOLEAN, true);
    });
}
