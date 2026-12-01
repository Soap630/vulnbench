package org.jdbi.v3.core.locator.internal;

public class ClasspathBuilder {
    private String path;
    public ClasspathBuilder appendFullyQualifiedClassName(Class<?> type) {
        path = type.getName().replace('.', '/'); return this;
    }
    public ClasspathBuilder appendVerbatim(String name) { path += "/" + name; return this; }
    public ClasspathBuilder setExtension(String extension) { path += "." + extension; return this; }
    public String build() { return path; }
}
