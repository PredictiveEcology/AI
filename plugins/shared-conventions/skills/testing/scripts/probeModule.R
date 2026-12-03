## A probe module: records what it sees of chosen objects, at .inputObjects and at init.
## Use it to test how simInit() and setupProject() hand objects to modules.
##
## source() this file, then:
##   probeModule("probe", modulePath, objs = c("studyArea", "rasterToMatch"))
##   sim <- probeRun(simInit(modules = "probe", objects = ..., paths = list(modulePath = modulePath)))
##   probeTable()     # one row per module and stage; one column per object
##
## Several probes can run in one call (give each its own name); a probe can also stand in for
## a real module: `params` adds defineParameter() lines (e.g. a .studyAreaExpectsBuffer), and
## `io` / `init` add code to its .inputObjects / init, as text.

probeModule <- function(name, modulePath, objs, params = character(), outputs = character(),
                        io = "", init = "", spatialExtent = "terra::ext(rep(0, 4))") {
  dir.create(file.path(modulePath, name), recursive = TRUE, showWarnings = FALSE)
  q <- function(x) paste0('"', x, '"')
  writeLines(sprintf('
defineModule(sim, list(name = "%1$s", version = list(%1$s = "0.0.1"), timeunit = "year",
  description = "probe", keywords = "", authors = person("A", "B"), childModules = character(0),
  timeframe = as.POSIXlt(c(NA, NA)), citation = list(), documentation = list(), loadOrder = list(),
  spatialExtent = %2$s, reqdPkgs = list(),
  parameters = bindrows(defineParameter("dummy", "numeric", 1, NA, NA, "")%3$s),
  inputObjects = bindrows(%4$s),
  outputObjects = bindrows(%5$s)))
doEvent.%1$s <- function(sim, eventTime, eventType) {
  if (eventType == "init") {
    %7$s
    if (!is.null(getOption("probe.log"))) getOption("probe.log")$record(sim, "%1$s", "init", c(%8$s))
  }
  invisible(sim)
}
.inputObjects <- function(sim) {
  %6$s
  if (!is.null(getOption("probe.log"))) getOption("probe.log")$record(sim, "%1$s", ".inputObjects", c(%8$s))
  sim
}', name, spatialExtent,
    paste0(if (length(params)) ", ", paste(params, collapse = ", ")),
    ## probeNeverSupplied: simInit() skips .inputObjects when every expected input is supplied
    paste(sprintf('expectsInput(%s, "ANY", "")', q(c(objs, "probeNeverSupplied"))), collapse = ", "),
    paste(c(outputs, 'createsOutput("probeDummy", "numeric", "")'), collapse = ", "),
    io, init, paste(q(objs), collapse = ", ")),
    file.path(modulePath, name, paste0(name, ".R")))
  invisible(file.path(modulePath, name))
}


## A short description: NA if absent; area (km2) and features for polygons; non-NA cells for rasters
probeDescribe <- function(x) {
  if (is.null(x)) return(NA_character_)
  if (inherits(x, "sf")) x <- terra::vect(x)
  if (inherits(x, "SpatVector"))
    return(sprintf("%.0f km2, %d feat", sum(terra::expanse(x)) / 1e6, nrow(x)))
  if (inherits(x, "SpatRaster")) return(sprintf("%d cells", sum(!is.na(terra::values(x)))))
  paste(class(x)[1], length(x))
}

## Run `expr` (e.g. simInit(), or spades(simInit())) with a fresh record
probeRun <- function(expr) {
  ## kept in an option, so a module can reach it from inside a simList
  log <- new.env()
  log$rows <- list()
  log$record <- function(sim, module, stage, objs)
    log$rows[[length(log$rows) + 1]] <- c(module = module, stage = stage,
                                          vapply(objs, function(o) probeDescribe(sim[[o]]), character(1)))
  old <- options(probe.log = log)
  on.exit(options(old))
  out <- expr
  assign(".probeLast", log$rows, envir = .probeEnv)
  invisible(out)
}
.probeEnv <- new.env()

probeTable <- function() {
  rows <- get0(".probeLast", envir = .probeEnv, ifnotfound = list())
  if (!length(rows)) return(data.frame())
  as.data.frame(do.call(rbind, rows))
}
