import java.lang.reflect.InvocationTargetException;
import java.util.ArrayList;
import java.util.List;

class Binding {
    final Boolean answer;
    Binding() { this(true); }
    Binding(Boolean answer) { this.answer = answer; }
}
class Util {
    static String fixEmptyAndTrim(String s) { return s == null || s.trim().isEmpty() ? null : s.trim(); }
}
class Whitelist {
    static final Whitelist INSTANCE = new Whitelist();
    static Whitelist all() { return INSTANCE; }
}
class ApprovalContext { static ApprovalContext create() { return new ApprovalContext(); } }
class RejectedAccessException extends RuntimeException {}
class ScriptApproval {
    static ScriptApproval get() { return new ScriptApproval(); }
    RejectedAccessException accessRejected(RejectedAccessException e, ApprovalContext c) {
        GroovySandbox.trace.add("rejected");
        return e;
    }
}
class Script { Binding binding; void setBinding(Binding value) { binding = value; } }
class GroovyShell {
    final Binding binding;
    final boolean configured;
    GroovyShell(Object loader, Binding binding, Object config) {
        this.binding = binding;
        configured = loader == GroovySandbox.LOADER && config == GroovySandbox.CONFIG;
    }
    Script parse(String expression) {
        GroovySandbox.trace.add("parse");
        return new Script();
    }
}
class GroovySandbox {
    static final List<String> trace = new ArrayList<>();
    static final Object LOADER = new Object(), CONFIG = new Object();
    static Object createSecureClassLoader(ClassLoader parent) { return LOADER; }
    static Object createSecureCompilerConfiguration() { return CONFIG; }
    static Object run(Script script, Whitelist w) { return script.binding.answer; }
    static Object run(GroovyShell shell, String expr, Whitelist w) {
        trace.add(expr + "/" + shell.configured + "/" + (w == Whitelist.all()));
        if (shell.binding.answer == null) throw new RejectedAccessException();
        return shell.binding.answer;
    }
    static boolean evaluate(FilterScript script, Binding binding) throws Exception {
        var method = FilterScript.class.getDeclaredMethod("evaluate", Binding.class);
        method.setAccessible(true);
        try { return (boolean) method.invoke(script, binding); }
        catch (InvocationTargetException e) {
            if (e.getCause() instanceof RejectedAccessException) throw (RejectedAccessException)e.getCause();
            throw e;
        }
    }
}
