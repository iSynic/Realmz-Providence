# Package versions

Current writers choose a schema by what a package contains. Imported scenarios
publish as schema v7, which keeps every complete native record the source
supplied, including dormant and unplaced ones, alongside the exact original
source assets. Newly authored scenarios and newly built application libraries
publish as schema v6. Both carry each map's complete signed native tile words
alongside compiled topology.

A Rebuilt Enhanced scenario that uses Status Effects or record Script Hooks
publishes as schema v8. A scenario with any monster on a Classic side other than
the party's (0) or the usual enemy side (1) publishes as schema v9, which keeps
each monster's exact Classic team; most imported Classic scenarios do. This
applies to imported and newly authored scenarios alike. When every monster side
is 0 or 1, a package keeps its v6, v7 or v8 schema and bytes. **Schema v9 packages need
Realmz Rebuilt 0.2.13 or later.**

Beta.5 introduced the v7/v6 split; beta.6 adds v8 and v9. Earlier releases keep
their documented schemas; their downloads and archives are not relabelled.
An older scenario package is upgraded by a new canonical export, not by changing
its manifest version. Explicit maintenance of an archived package retains its
original contract unless a source-backed migration is performed.

Schemas v3–v8 and their hashes remain immutable. Readers retain support for old
archives. V6 representation does not enable imported-only compatibility exceptions
in fresh projects: missing references and undefined random weapon tables remain
authoring errors, while source-supported signed Monster magic values are valid.

Current publication uses version-neutral export entry points. The historical
`compile_rebuilt_v3_document_set` entry points retain their former authored-v3
behavior and constraints for compatibility callers; they are not the current
product publishing path.

The portable editor snapshot is a different format, currently version 40. Its
version describes editor truth rather than the runtime package. Local cache and
saved-game versions also have independent owners; their numbers are not a product
completion score.

A rebuilt stock library has a new verified package identity. Export finalization
must use its matching package/catalog context, and playtest needs a compatible
separate Rebuilt installation. Preserve the old pinned library for archived
packages that still reference it; a new hash does not authorize silent substitution.
