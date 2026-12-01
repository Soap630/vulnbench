class Probe {
    public static void main(String[] args) throws Exception {
        var filter = FilterScript.parse("axisLabel", null);
        System.out.println(FilterScript.parse("  ", filter) == filter);
        System.out.println(GroovySandbox.trace);
        for (boolean value : new boolean[] {true, false})
            System.out.println(GroovySandbox.evaluate(filter, new Binding(value)));
        try { GroovySandbox.evaluate(filter, new Binding(null)); }
        catch (RejectedAccessException e) { System.out.println("denied"); }
        System.out.println(GroovySandbox.trace);
    }
}
