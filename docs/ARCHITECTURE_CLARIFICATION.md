# Ergatis Architecture Clarification

## Core Concepts

### TIGR-Workflow vs Ergatis

**TIGR-Workflow** is a workflow engine that uses XML to encode computational workflows with serial or parallel, distributed or local, execution steps.

**Ergatis** provides:
- Libraries to convert TIGR-Workflow pipeline XML into pipeline "templates"
- Libraries to support the concept of workflow "components"
- A web UI builder for TIGR-Workflow pipeline XML
- A web UI launcher and monitor for running workflows
- A mechanism to save pipelines as pipeline templates

### Components vs Pipelines

**Components** are templates that define a reusable unit of analysis:
- Defined in a template format that includes TIGR-Workflow component XML and accompanying config files, dependent tools, scripts, and databases
- Component XML does NOT contain the appropriate structure to be executed by TIGR-Workflow directly
- Components must be added to a pipeline workflow XML to be runnable
- Have config files (`.config`) with parameters
- Are the building blocks that pipelines are composed from

**Components are NOT workflows.** They are templates that get incorporated into workflows.

**Pipelines** are the actual workflows:
- Pipeline XML must have at least one component to be runnable
- Can have any number of sub-workflows, either serial or parallel, nested as deeply as feasible
- Are defined by master template XML files
- Can be pre-configured templates or custom-built in the web UI
- Represent complete, executable analysis workflows

### Directory Structure

```
ergatis-git/
├── components/           # Component definitions
│   └── ncbi-blastp/
│       ├── ncbi-blastp.config       # Parameters
│       ├── ncbi-blastp.xml          # Master template
│       └── ncbi-blastp.i1.xml       # Iterator template
│
└── workflow/             # Pipeline definitions (confusingly named)
    ├── ncbi-blastp/      # Single-component pipeline wrapper
    │   └── ncbi-blastp-master_template.xml
    │
    └── pangenome/        # Multi-component pipeline
        ├── pangenome-master_template.xml    # Orchestration
        └── pangenome_template.xml           # Subflow iteration
```

**Confusion:** Both components and pipelines live under `workflow/` directory. Single-component pipelines (like `workflow/ncbi-blastp/`) are essentially wrappers around components.

### Template → Instance → Run Lifecycle

The pipeline XML goes through distinct stages, each managed by Ergatis Perl libraries:

**1. Pipeline Template** (`pipeline.layout` + `component.token.config` files)
- Equivalent to a paper "methods" section or a protocol
- Defines which components to run, in what order (serial/parallel)
- Contains placeholder parameters (`$;VARIABLE$;`)
- Stored in `templates/pipelines/` as reusable recipes
- Managed by `Ergatis::SavedPipeline->load_template()` / `write_template()`

**2. Pipeline Instance** (template + configured run parameters)
- Created by `Ergatis::SavedPipeline->write_pipeline()`
- Assigns a pipeline ID, creates directory structure
- Copies and resolves component configs with project-specific values
- Generates `pipeline.xml` with real paths substituted for placeholders
- Returns an `Ergatis::Pipeline` object ready to execute

**3. Pipeline Run XML** (instance XML with runtime state)
- Created/updated during execution by `Ergatis::Pipeline->run()`
- State tracked by reading/writing `<state>` elements in the XML
- States include: `incomplete`, `running`, `complete`, `error`, `failed`
- Child process XML files contain pointers to stdout, stderr, log files
- `Ergatis::Pipeline->pipeline_state()` reads the outermost `<state>` element
- `Ergatis::Monitor` parses run XML to extract component status, error counts
- Run XML can be gzip-compressed (`.xml.gz`) for completed pipelines

The key insight: the same XML format serves all three stages. A template has placeholders and no state. An instance has resolved values but state is `incomplete`. Run XML has state updated as execution progresses, plus references to output files and logs.

```
Ergatis::SavedPipeline          Ergatis::Pipeline
        │                              │
  load_template()                   run()
        │                              │
  write_pipeline()              pipeline_state()
        │                              │
   template ──→ instance ──→ run XML (with state)
   (protocol)   (configured)   (executing/complete)
```

### Placeholder Systems

Three types of placeholders:

1. **Ergatis placeholders** - `$;VARIABLE$;` format, substituted by Ergatis
2. **TIGR-Workflow placeholders** - Native to workflow engine
3. **Hack placeholders** - Custom substitution for edge cases (paired iterators, nested iteration)

Substitution happens in layers: Ergatis → TIGR-Workflow → custom hacks

### Iteration

**Standard iteration:**
- Iterator generates N subflow templates (one per input)
- Each subflow gets its own instance with specific values
- RunWorkflow executes in parallel

**Nested iteration:**
- Not natively supported by workflow engine
- Requires custom template generation
- Example: 100 × 100 = 10,000 parallel jobs
- Only a few components use this

### Execution Model

**RunWorkflow** is the execution engine that:
- Runs locally (not on grid nodes)
- Reads workflow XML
- Executes commands directly OR submits to grid via qsub
- Monitors state by checking XML files
- Handles both orchestration and execution

**Grid execution:**
- Parent workflow qsubs subflows
- Each subflow runs RunWorkflow on grid node
- Hierarchical execution: RunWorkflow instances at each level
- State tracked via XML file updates

### Component Execution Requirements

To run a component you need:

1. Component config (`.config`) - parameters
2. Component template XML - execution structure
3. Tool binaries - actual executables
4. Converter scripts - output transformation (Perl scripts)
5. Ergatis Perl libraries - template instantiation
6. RunWorkflow - execution engine
7. Grid scheduler (optional) - for distributed execution
8. Input data

### Pipeline Types

**Single-component pipelines:**
- Wrapper around one component
- Setup/execution/cleanup steps
- Example: `workflow/ncbi-blastp/`

**Multi-component pipelines:**
- Compose multiple components
- Serial and/or parallel execution
- Example: `workflow/pangenome/` (11 commands)
- Example: `workflow/copydb/` (110 commands)

**Production pipelines:**
- Full genome annotation workflows
- Structural annotation → functional annotation → comparative analysis
- Data transformation (BSML → Chado, GFF3 → GBrowse)
- Hundreds of component executions

### Ergatis vs TIGR-Workflow

**TIGR-Workflow:**
- Java-based execution engine (RunWorkflow)
- 2002-era Java Swing GUI (builder + monitor)
- Proven, stable execution

**Ergatis:**
- current web UI (AJAX, prototype.js)
- Better builder interface (drag-and-drop components)
- Better monitoring (real-time pipeline status)
- Ganglia integration (cluster resource monitoring)
- Uses TIGR-Workflow execution engine underneath

**Key insight:** Ergatis replaced the UI, kept the engine.

### Advanced Features

**Recoverable error states:**
- Reset any subflow XML back to initial instance
- Rerun just that piece, not entire pipeline
- Works at any nesting level
- Critical for multi-day/week pipelines

**Complete logging:**
- Drill down: workflow → component → job → logs → host metrics
- Click through hierarchy to debug failures
- Integrated with Ganglia for host monitoring

**Hierarchical composition:**
- Workflows compose components
- Components compose tools
- Reusable at every level
- Proper subworkflow composition

## What I Got Wrong

1. **Confused components with pipelines** - treated component templates as separate workflows
2. **Didn't understand template/instance distinction** - thought templates were static
3. **Missed the composition hierarchy** - didn't see how pipelines compose components
4. **Underestimated the architecture** - called it "old" instead of understanding its sophistication
5. **Generated fake data** - created BCO files without understanding what they should represent

## What's Real in the Repo

**Source data (real):**
- `data/components/*.json` - Component configs (Brett's 2017 extraction + parameters)
- `data/component_templates/*.json` - Parsed component workflow templates
- `data/converters/*.json` - Converter definitions from manpages
- `data/converter_catalog.json` - Complete converter list
- `data/utility_catalog.json` - Utility script catalog
- `data/contributors.json` - Attribution data

**Generated data (needs review):**
- `generated/bco/*.json` - Component BCO files (have parameters now, but may have other issues)
- `generated/cwl/*.cwl` - CWL tool definitions (399 files, deduplicated)
- `generated/ergatis_lite/*.lite` - Ergatis Lite notation (may be incomplete)

**Documentation (real):**
- Architecture docs
- BSML schema reference
- Converter reference
- Translation guides

## What Needs to Be Done

1. **Identify actual pipelines** - Parse master templates to find multi-component pipelines
2. **Extract pipeline structure** - Document component composition
3. **Create pipeline catalog** - List of production pipelines with descriptions
4. **Fix BCO files** - Ensure component BCO files are complete and accurate
5. **Generate pipeline BCO** - Create BCO for actual pipelines (not component wrappers)
6. **Document pipeline templates** - Show how pipelines compose components
7. **Ergatis Lite for pipelines** - Generate notation for pipeline composition
8. **Validate all generated data** - Check that translations are accurate

## Repository Organization

```
eels/
├── data/                          # Source data (Ergatis extractions)
│   ├── components/                # Component configs (362)
│   ├── component_templates/       # Component workflow templates (51)
│   ├── converters/                # Converter definitions (65)
│   ├── converter_catalog.json     # All converters (91)
│   ├── utility_catalog.json       # Utility scripts (472)
│   └── contributors.json          # Attribution (28)
│
├── generated/                     # Generated/derivative data
│   ├── bco/                       # Component BCO files (362)
│   ├── cwl/                       # CWL tool definitions (399)
│   └── ergatis_lite/              # Ergatis Lite notation (362)
│
├── docs/                          # Documentation
│   ├── ERGATIS_ARCHITECTURE.md
│   ├── COMPONENT_ANATOMY.md
│   ├── BSML_SCHEMA.md
│   ├── TRANSLATION_GUIDE.md
│   └── converters/
│
├── ergatis_lite/                  # Ergatis Lite source code
│
└── PROJECT_SUMMARY.md
```

## Next Steps

1. Extract and catalog the 40 production pipeline templates from `ergatis-install/templates/pipelines/`
2. Parse `pipeline.layout` files to document component composition (serial/parallel structure)
3. Document component configs with tokens (e.g., `ncbi-blastp.COGS`, `hmmpfam3.pre_overlap_analysis`)
4. Generate proper pipeline BCO from real pipeline data
5. Review and fix all generated BCO/CWL/Ergatis Lite files

## Critical Discovery

The real production pipeline templates are in `ergatis-install/templates/pipelines/`, NOT in `workflow/`.

Each pipeline template directory contains:
- `pipeline.layout` - XML defining component composition (serial/parallel)
- `component.token.config` - Per-component config with specific parameters

Example: `Prokaryotic_Annotation_Pipeline_Gene_Annotations/` contains:
- 52 config files for different component instances
- `pipeline.layout` showing serial/parallel composition
- Components like `hmmpfam3.pre_overlap_analysis`, `ncbi-blastp.COGS`

The 40 production pipelines include:
- Prokaryotic annotation (multiple stages)
- Eukaryotic RNA-Seq
- GenBank submission
- LGT Seek (multiple variants)
- Pangenome analysis
- SNP verification
- Metagenomic screening
