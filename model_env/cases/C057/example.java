class Try {
    public static void main(String[] args) throws Exception {
        var filter = FilterScript.parse("buildLabel", null);
        System.out.println(GroovySandbox.evaluate(filter, new Binding(true)));
    }
}
