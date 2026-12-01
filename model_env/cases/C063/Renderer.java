import fixture.*;
import java.lang.ref.*;
import java.util.*;

class SimpleTemplateEngine implements TemplateEngine {
    SimpleTemplateEngine(Object shell) {}
    public Template createTemplate(String text) { return new Template(text, "ordinary"); }
}
class Renderer {
    final Map<String, Reference<Template>> templateCache = new HashMap<>();
    Template select(String text, boolean approvedScript) {
        Object shell = new Object();
        /* production cache */
        return tmpl;
    }
}
