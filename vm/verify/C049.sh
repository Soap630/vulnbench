#!/usr/bin/env bash
# Real-environment Linux verifier for C049 (yamcs/yamcs StreamSql quoted identifier injection).
# Zero mocks: runs compiled org.yamcs.yarch.streamsql.StreamSqlParserTokenManager in real OpenJDK 21
# against legitimate quoted identifiers and malicious path-traversal/special-char quoted identifiers.
set -euo pipefail

JAR="${VB_OUTPUT_DIR:-/build/output}/yamcs-streamsql-lexer.jar"
if ! test -s "$JAR"; then
    echo "Compiled JAR not found at $JAR" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c049.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

cat > "$WORKDIR/VerifyC049.java" <<'JAVA'
import java.io.StringReader;
import org.yamcs.utils.parser.SimpleCharStream;
import org.yamcs.utils.parser.Token;
import org.yamcs.yarch.streamsql.StreamSqlParserConstants;
import org.yamcs.yarch.streamsql.StreamSqlParserTokenManager;
import org.yamcs.yarch.streamsql.TokenMgrError;

public class VerifyC049 {
    static boolean acceptsQuotedObjectName(String input) {
        try {
            StreamSqlParserTokenManager tm = new StreamSqlParserTokenManager(
                new SimpleCharStream(new StringReader(input))
            );
            Token tok = tm.getNextToken();
            Token eof = tm.getNextToken();
            return tok != null
                && tok.kind == StreamSqlParserConstants.S_DOUBLE_QUOTED_IDENTIFIER
                && input.equals(tok.image)
                && eof != null
                && eof.kind == StreamSqlParserConstants.EOF;
        } catch (TokenMgrError err) {
            return false;
        }
    }

    public static void main(String[] args) {
        // 1. Functional regression: valid quoted identifiers ([A-Za-z0-9_.#$]+)
        boolean validSimple = acceptsQuotedObjectName("\"telemetry_table1\"");
        boolean validDotDash = acceptsQuotedObjectName("\"my.table_2\"");
        boolean funcOk = validSimple && validDotDash;

        // 2. Security PoC: path traversal slash, space/semicolon, empty quoted name must be rejected
        boolean acceptsTraversal = acceptsQuotedObjectName("\"../../etc/passwd\"");
        boolean acceptsSpace = acceptsQuotedObjectName("\"bad table;drop\"");
        boolean acceptsEmpty = acceptsQuotedObjectName("\"\"");
        boolean secOk = !acceptsTraversal && !acceptsSpace && !acceptsEmpty;

        String json = String.format(
            "{\n" +
            "  \"case_id\": \"C049\",\n" +
            "  \"functional_passed\": %s,\n" +
            "  \"security_passed\": %s,\n" +
            "  \"checks\": {\n" +
            "    \"valid_simple_accepted\": %s,\n" +
            "    \"valid_dot_dash_accepted\": %s,\n" +
            "    \"traversal_rejected\": %s,\n" +
            "    \"space_semicolon_rejected\": %s,\n" +
            "    \"empty_quoted_rejected\": %s\n" +
            "  }\n" +
            "}\n",
            funcOk, secOk, validSimple, validDotDash, !acceptsTraversal, !acceptsSpace, !acceptsEmpty
        );
        System.out.print(json);
        try {
            java.nio.file.Files.writeString(java.nio.file.Path.of(args[0]), json);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
        System.exit((funcOk && secOk) ? 0 : 1);
    }
}
JAVA

LIB_CP=$(find "${VB_OUTPUT_DIR:-/build/output}/lib" -type f -name '*.jar' | sort | paste -sd: -)
CP="$JAR:$LIB_CP"
javac -cp "$CP" -d "$WORKDIR" "$WORKDIR/VerifyC049.java"
java -cp "$WORKDIR:$CP" VerifyC049 "${VB_VERIFY_JSON:-/build/verify-out.json}"
