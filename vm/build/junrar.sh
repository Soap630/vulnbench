set -x
version=$(sed -n 's/^version=//p' gradle.properties)
test "$version" = 7.5.7
mkdir -p /build/classes /build/output/lib
find src/main/java -name '*.java' | sort > /build/java-sources
javac --release 8 -cp /build/slf4j-api.jar -d /build/classes @/build/java-sources
if test -d src/main/resources; then cp -R src/main/resources/. /build/classes/; fi
jar --create --file "/build/output/junrar-$version.jar" -C /build/classes .
cp /build/slf4j-api.jar /build/output/lib/
cat > /build/Load.java <<'JAVA'
class Load {
    public static void main(String[] args) throws ReflectiveOperationException {
        System.out.println(Class.forName("com.github.junrar.Junrar").getName());
    }
}
JAVA
java -cp "/build/output/junrar-$version.jar:/build/output/lib/slf4j-api.jar" /build/Load.java
