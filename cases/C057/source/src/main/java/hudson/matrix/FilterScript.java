class FilterScript {
    private final Script script;

    FilterScript(Script script) {
        this.script = script;
    }

    /**
     * @param context
     *      Variables the script will see.
     */
    private boolean evaluate(Binding context) {
        script.setBinding(context);
        try {
            return TRUE.equals(GroovySandbox.run(script, Whitelist.all()));
        } catch (RejectedAccessException x) {
            throw ScriptApproval.get().accessRejected(x, ApprovalContext.create());
        }
    }

    /**
     * @since 1.541
     */
    public static FilterScript parse(String expression, FilterScript defaultScript) {
        if (Util.fixEmptyAndTrim(expression)==null)
            return defaultScript;

        GroovyShell shell = new GroovyShell(GroovySandbox.createSecureClassLoader(FilterScript.class.getClassLoader()), new Binding(), GroovySandbox.createSecureCompilerConfiguration());

        return new FilterScript(shell.parse(expression));
    }

}
