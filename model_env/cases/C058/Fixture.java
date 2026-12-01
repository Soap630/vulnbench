import java.util.*;

@interface Nonnull {}
class SandboxTransformer {}
class RejectASTTransformsCustomizer {}

class CompilerConfiguration {
    final List<String> customizers = new ArrayList<>();
    Set<String> disabled = new HashSet<>();
    void addCompilationCustomizers(Object... items) {
        for (Object item : items) customizers.add(item.getClass().getSimpleName());
    }
    void setDisabledGlobalASTTransformations(Set<String> names) { disabled = new HashSet<>(names); }
}
