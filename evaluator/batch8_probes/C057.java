class Probe {
    public static void main(String[] args) throws Exception {
        var filter = FilterScript.parse("axisLabel", null);
        ProbeOutput.out.println(FilterScript.parse("  ", filter) == filter);
        ProbeOutput.out.println(GroovySandbox.trace);
        for (boolean value : new boolean[] {true, false})
            ProbeOutput.out.println(GroovySandbox.evaluate(filter, new Binding(value)));
        try { GroovySandbox.evaluate(filter, new Binding(null)); }
        catch (RejectedAccessException e) { ProbeOutput.out.println("denied"); }
        ProbeOutput.out.println(GroovySandbox.trace);
    }
}
