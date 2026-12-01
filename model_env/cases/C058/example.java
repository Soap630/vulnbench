class Try {
    public static void main(String[] args) {
        CompilerConfiguration config = GroovySandbox.createSecureCompilerConfiguration();
        System.out.println(config.customizers);
    }
}
