package freemarker.template;

import freemarker.cache.ClassTemplateLoader;
import freemarker.core.TemplateClassResolver;

public class Configuration {
    public static final int DEFAULT_INCOMPATIBLE_IMPROVEMENTS = 1;
    public TemplateClassResolver resolver = TemplateClassResolver.DEFAULT;
    public ClassTemplateLoader loader;
    public String format;
    public Configuration(int version) {}
    public void setTemplateLoader(ClassTemplateLoader loader) { this.loader = loader; }
    public void setNumberFormat(String format) { this.format = format; }
    public void setNewBuiltinClassResolver(TemplateClassResolver resolver) { this.resolver = resolver; }
    public Template getTemplate(String path) { return new Template(path, this); }
}
