set -x
if test -f /build/jdk.tar.gz; then
    mkdir -p /build/jdk
    tar xzf /build/jdk.tar.gz --strip-components=1 -C /build/jdk
    export JAVA_HOME=/build/jdk PATH="/build/jdk/bin:$PATH"
fi
tar -xf /build/repository.tar.gz -C /build/home
export MAVEN_OPTS="-Duser.home=/build/home -Xmx1000m"
mvn -v
mvn -o -B -ntp -s /build/settings.xml -Dmaven.repo.local=/build/home/repository -Dmaven.test.skip=true -Dmaven.javadoc.skip=true package
find . -type f \( -path '*/target/*.jar' -o -path '*/target/*.hpi' \) ! -path '*/target/*/*' -exec cp --parents '{}' /build/output/ \;
test -n "$(find /build/output -type f -print -quit)"
