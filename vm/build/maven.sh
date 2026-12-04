set -x
if test -f /build/jdk.tar.gz; then
    mkdir -p /build/jdk
    tar xzf /build/jdk.tar.gz --strip-components=1 -C /build/jdk
    export JAVA_HOME=/build/jdk PATH="/build/jdk/bin:$PATH"
fi
tar -xf /build/repository.tar.gz -C /build/home
export MAVEN_OPTS="-Duser.home=/build/home -Xmx1000m"
mvn -v
MVN_EXTRA=""
TEST_FLAG="-Dmaven.test.skip=true"
if test -s /build/target; then
    MVN_EXTRA="$MVN_EXTRA -pl $(cat /build/target) -am"
fi
if test -s /build/module; then
    MOD_FLAGS="$(cat /build/module)"
    MVN_EXTRA="$MVN_EXTRA $MOD_FLAGS"
    case "$MOD_FLAGS" in
        *-DskipTests*) TEST_FLAG="" ;;
    esac
fi
# shellcheck disable=SC2086
mvn -o -B -ntp -s /build/settings.xml -Dmaven.repo.local=/build/home/repository $TEST_FLAG -Dmaven.javadoc.skip=true $MVN_EXTRA package
find . -type f \( -path '*/target/*.jar' -o -path '*/target/*.hpi' \) ! -path '*/target/*/*' -exec cp --parents '{}' /build/output/ \;
test -n "$(find /build/output -type f -print -quit)"
