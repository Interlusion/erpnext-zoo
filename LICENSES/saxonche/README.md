# Notices for saxonche

The image holds [saxonche](https://pypi.org/project/saxonche/) because haflinger_saddle depends on [Haflinger](https://pypi.org/project/haflinger/), which validates incoming e-invoices with it. saxonche is SaxonC-HE: The Saxon XSLT and XQuery Processor from Saxonica Limited (<https://www.saxonica.com/>), compiled to a native library with GraalVM Community Edition. Its wheel carries no licence files or notices, so the image carries these, in `/usr/local/share/licenses/saxonche/` ([ADR-006](../../docs/arc42/adr/ADR-006-saxonche-in-the-image.md)).

Compiled for: saxonche 13.1.1

The smoke test fails when the image holds another saxonche version; then check the components again and update this directory and the line above.

| Directory | Component | Licence | Source |
|:--|:--|:--|:--|
| `saxon/` | Saxon-HE 13.1 (SaxonC-HE 13.1.1), with JLine 2 and the XML Resolver | MPL-2.0 (Saxon's own code; most files "Incompatible With Secondary Licenses"); JLine 2: BSD-3-Clause; XML Resolver: Apache-2.0 | The `notices/` directory of Saxonica's `SaxonCHE-linux-x86_64-13-1-1.zip` (downloads.saxonica.com), unchanged |
| `graalvm/` | GraalVM Community Edition 25.0.1 (Native Image runtime) | GPL-2.0 with the Classpath Exception, and the third-party licences it lists | `LICENSE` and `THIRD_PARTY_LICENSE.txt` of github.com/oracle/graal at tag `vm-25.0.1`, unchanged |
| `openjdk/` | The OpenJDK 25.0.1 class library compiled into it (`java.base`, `java.xml`) | GPL-2.0 with the Classpath Exception; the third-party notices of the two modules | `LICENSE`, `ASSEMBLY_EXCEPTION`, `ADDITIONAL_LICENSE_INFO` and `src/<module>/share/legal/` of github.com/openjdk/jdk25u at tag `jdk-25.0.1+8`, unchanged |
| `icu4j/` | ICU4J 72 | Unicode-3.0 / ICU licence, with the third-party terms in the file | `icu4j/main/shared/licenses/LICENSE` of github.com/unicode-org/icu at tag `release-72-1`, unchanged |

How the components were found (2026-12-10): the Java packages named in `saxonche.libs/libsaxonc-core-he-*.so.13.1.1` of the wheel `saxonche-13.1.1-cp314-cp314-manylinux_2_24_x86_64.whl` (SHA-256 `a424520ec53d0f3b4714c26f44432f8ede7ab17fc89b73e2301640159657b2e9`): `net.sf.saxon` (Saxon), `com.ibm.icu` with ICU data 72 (ICU4J), `org.xmlresolver`, `org.jline`, `com.oracle.svm` and `jdk.graal.compiler` ("GraalVM CE 25.0.1+8.1"), and the JDK's `java.*`, `sun.*` and `com.sun.org.apache.*` (`java.base`, `java.xml`). Names that appear only a few times (for example of `java.desktop`) were not counted as compiled in; that is a judgement from the binary, not a statement by Saxonica.
