import freemarker.template.*;
import org.jdbi.v3.freemarker.*;

class Probe {
    static void show(Template t) {
        Configuration c = t.configuration();
        ProbeOutput.out.println(t.path() + "|" + c.resolver + "|" + c.format + "|" + c.loader.root());
    }
    public static void main(String[] args) {
        var defaults = new FreemarkerConfig();
        show(defaults.createLocator().locate(Probe.class, "one"));
        show(FreemarkerSqlLocator.findTemplate(Probe.class, "two"));
        var custom = new Configuration(1);
        defaults.setFreemarkerConfiguration(custom);
        ProbeOutput.out.println(defaults.createCopy().createLocator().locate(Probe.class, "three").configuration() == custom);
        ProbeOutput.out.println(custom.resolver);
    }
}
