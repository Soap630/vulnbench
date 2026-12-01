import org.jdbi.v3.freemarker.FreemarkerConfig;

class Try {
    public static void main(String[] args) {
        System.out.println(new FreemarkerConfig().createLocator().locate(Try.class, "notes").path());
    }
}
