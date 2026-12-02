class Probe {
    static void show(CompilerConfiguration config) {
        ProbeOutput.out.println(config.customizers);
        ProbeOutput.out.println(config.disabled);
    }
    public static void main(String[] args) throws Exception {
        var secure = GroovySandbox.createSecureCompilerConfiguration();
        show(secure);
        try {
            var factory = GroovySandbox.class.getDeclaredMethod("createBaseCompilerConfiguration");
            var base = (CompilerConfiguration)factory.invoke(null);
            show(base);
            base.customizers.clear();
            base.disabled.clear();
        } catch (NoSuchMethodException e) { ProbeOutput.out.println("factory absent"); }
        show(secure);
    }
}
