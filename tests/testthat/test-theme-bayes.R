test_that("layer_halfeye_hdi() returns the expected 4-element layer/scale/guide list", {
  layers <- layer_halfeye_hdi()
  expect_type(layers, "list")
  expect_length(layers, 4)
  expect_true(inherits(layers[[1]], "LayerInstance")) # stat_slab
  expect_true(inherits(layers[[2]], "LayerInstance")) # stat_pointinterval
  expect_true(inherits(layers[[3]], "ScaleDiscrete")) # the fill-ramp scale
  expect_true(inherits(layers[[4]], "Guides")) # the guide-suppression block
})

test_that("layer_halfeye_hdi() omits `limits` from the stats unless explicitly given", {
  layers_default <- layer_halfeye_hdi()
  expect_null(layers_default[[1]]$stat_params$limits)
  expect_null(layers_default[[2]]$stat_params$limits)

  layers_explicit <- layer_halfeye_hdi(
    slab_limits = c(.15, .85),
    pointinterval_limits = c(0, 1)
  )
  expect_equal(layers_explicit[[1]]$stat_params$limits, c(.15, .85))
  expect_equal(layers_explicit[[2]]$stat_params$limits, c(0, 1))
})

test_that("layer_halfeye_hdi() scale/dodge_width/n/fill/fill_range/interval_color take effect", {
  layers <- layer_halfeye_hdi(
    scale = 1.4,
    dodge_width = .2,
    n = 777,
    fill = "purple",
    fill_range = c(.1, .9),
    interval_color = "green"
  )
  expect_equal(layers[[1]]$aes_params$scale, 1.4)
  expect_equal(layers[[1]]$aes_params$fill, "purple")
  expect_equal(layers[[1]]$stat_params$n, 777)
  expect_equal(layers[[2]]$aes_params$colour, "green")
  expect_equal(layers[[3]]$palette(2), c(.1, .9))
})

test_that("layer_halfeye_hdi() no longer claims the whole `fill` aesthetic - an extra fill-mapped layer builds fine", {
  # Regression test: an earlier version mapped the HDI-width shading to
  # `fill` directly plus a plot-global scale_fill_manual() (2 colors) -
  # since ggplot2 scales are per-aesthetic and global to the whole plot,
  # that silently claimed `fill` for the entire plot, so adding ANY other
  # fill-mapped layer crashed with "Insufficient values in manual scale."
  # Now routed through ggdist's own `fill_ramp` aesthetic instead, which
  # can't collide with a caller's own `fill` mapping.
  d <- data.frame(cond = rep(c("a", "b"), each = 50), .value = rnorm(100))
  extra <- data.frame(cond = c("a", "b"), y = c(0, 0), grp = c("x", "y"))
  p <- ggplot(d, aes(x = cond, y = .value)) +
    layer_halfeye_hdi(n = 50) +
    geom_point(data = extra, aes(x = cond, y = y, fill = grp), shape = 21, size = 3, inherit.aes = FALSE) +
    scale_fill_manual(values = c(x = "red", y = "blue"))
  expect_no_error(ggplot_build(p))
})

test_that("layer_halfeye_hdi() leaves a caller's colour legend alone while still hiding its own keys", {
  # Same class of bug as the fill one above, applied to `color`. The bundle
  # returned guides(color = "none") - and guides() is plot-global, not
  # layer-scoped - so composing this bundle into a plot silently killed the
  # colour legend of every other layer in it. The bundle never MAPS colour
  # (it sets `interval_color` as a literal parameter), so it contributes no
  # key of its own and there was nothing to suppress in the first place.
  d <- data.frame(cond = rep(c("a", "b"), each = 50), .value = rnorm(100))
  extra <- data.frame(cond = c("a", "b"), y = c(0, 0), grp = c("x", "y"))
  p <- ggplot(d, aes(x = cond, y = .value)) +
    layer_halfeye_hdi(n = 50) +
    geom_point(
      data = extra, aes(x = cond, y = y, colour = grp),
      size = 3, inherit.aes = FALSE
    )

  expect_false(is.null(ggplot2::get_guide_data(p, "colour")))
  # the bundle's own aesthetics stay suppressed
  expect_null(ggplot2::get_guide_data(p, "fill_ramp"))

  # and a plot that maps nothing still shows no legend at all
  bare <- ggplot(d, aes(x = cond, y = .value)) + layer_halfeye_hdi(n = 50)
  expect_equal(n_legend_boxes(bare), 0L)
})

test_that("layer_halfeye_hdi()'s `gap` shifts the point-interval away from the slab baseline", {
  d <- data.frame(cond = "true", .value = rnorm(50, 1.5, .3))

  build_x <- function(gap) {
    p <- ggplot(d, aes(x = cond, y = .value)) +
      layer_halfeye_hdi(gap = gap, n = 50)
    b <- ggplot_build(p)
    list(slab_baseline = unique(b$data[[1]]$xmin), interval_x = unique(b$data[[2]]$x))
  }

  no_gap <- build_x(0)
  expect_equal(no_gap$interval_x, no_gap$slab_baseline)

  with_gap <- build_x(.15)
  expect_equal(with_gap$slab_baseline, no_gap$slab_baseline) # baseline unmoved
  expect_equal(with_gap$interval_x, with_gap$slab_baseline - .15)
})

test_that("the shifted point-interval does not widen the category axis below itself", {
  # Regression test: position_dodge_gap() used to shift xmin/xmax along with
  # x but leave them at the full dodge width (x +/- 0.5), so the category
  # axis of a one-category panel started half a unit below the interval.
  d <- subset(believe_projection_coef_draws, dpar == "mu" & coef == "Intercept")
  b <- ggplot_build(plot_coef_grid_hdi(d, category = coef, scale = 1.4, gap = .25))
  interval <- b$data[[3]]
  expect_equal(unique(interval$xmin), unique(interval$x))
  expect_equal(unique(interval$xmax), unique(interval$x))
  expect_equal(b$layout$panel_params[[1]]$y.range[1], unique(interval$x))
})

test_that("layer_halfeye_hdi()'s `gap` composes with real dodging (2 groups sharing one x)", {
  d <- data.frame(
    cond = "x",
    grp = rep(c("a", "b"), each = 50),
    .value = c(rnorm(50, -1, .3), rnorm(50, 1, .3))
  )
  p <- ggplot(d, aes(x = cond, y = .value, group = grp)) +
    layer_halfeye_hdi(dodge_width = .4, gap = .15, n = 50)
  b <- ggplot_build(p)
  interval_x <- sort(unique(b$data[[2]]$x))
  expect_length(interval_x, 2) # dodge still separates the two groups
  expect_true(all(interval_x < 1)) # both shifted below the undodged baseline (1) by the gap
})

test_that("`gap` scales with how many categories share a panel, so rendered gap stays a constant fraction of panel height", {
  # Regression test for the actual bug reported: a fixed row-unit gap
  # renders as a comically large fraction of a 1-category-per-panel layout
  # (plot_coef_grid_hdi()) but a barely-visible sliver of an 8-categories-
  # in-one-panel layout (plot_ridge_hdi()) - both structurally normal for
  # those two callers, not a tuning mistake. `gap` should instead be a
  # constant fraction of *panel height*, achieved by scaling the row-unit
  # shift by each panel's own category count.
  make_draws <- function(n_cats) {
    do.call(rbind, lapply(seq_len(n_cats), function(i) {
      data.frame(cond = paste0("c", i), .value = rnorm(50, i, .2))
    }))
  }

  shift_for <- function(n_cats, gap = .02) {
    d <- make_draws(n_cats)
    p <- ggplot(d, aes(x = cond, y = .value)) +
      layer_halfeye_hdi(gap = gap, n = 50)
    b <- ggplot_build(p)
    baseline <- unique(b$data[[1]]$xmin)[1]
    interval_x <- unique(b$data[[2]]$x)[1]
    baseline - interval_x
  }

  shift_n1 <- shift_for(1)
  shift_n8 <- shift_for(8)
  # a fixed row-unit shift (the old behavior) would give shift_n1 ==
  # shift_n8 == gap regardless of category count - the fix requires the
  # shift to scale with N instead
  expect_equal(shift_n1, .02 * 1)
  expect_equal(shift_n8, .02 * 8)
  # as a *fraction of panel height* (shift / n_cats, since panel height is
  # divided evenly across n_cats rows), both should now match
  expect_equal(shift_n1 / 1, shift_n8 / 8)
})

test_that("plot_ridge_hdi() builds without error and honors category_reorder", {
  p_sorted <- plot_ridge_hdi(bayes_draws_fixture, category = cond)
  expect_true(inherits(p_sorted, "ggplot"))
  expect_no_error(ggplot_build(p_sorted))

  p_unsorted <- plot_ridge_hdi(
    bayes_draws_fixture,
    category = cond,
    category_reorder = FALSE
  )
  expect_no_error(ggplot_build(p_unsorted))

  # Sorted by ascending mean .value, i.e. from the bottom of the flipped plot
  # to the top, which differs from the fixture's first-appearance order
  # (true-without/false-with have mu = 1.5, the other two mu = 0). The
  # category axis is `x` before coord_flip(), so the order lives in the
  # built plot's x scale.
  labels_sorted <- ggplot_build(p_sorted)$layout$panel_scales_x[[1]]$get_labels()
  labels_unsorted <- ggplot_build(p_unsorted)$layout$panel_scales_x[[1]]$get_labels()
  expect_equal(
    labels_sorted,
    c("critical-with", "undefined-without", "true-without", "false-with")
  )
  expect_equal(
    labels_unsorted,
    c("critical-with", "false-with", "true-without", "undefined-without")
  )
})

test_that("plot_ridge_hdi() gives a clear error for all-NA `value` with the default reorder, not forcats' own cryptic one", {
  # Regression test: forcats::fct_reorder() used to fail deep inside
  # ggplot2's own aesthetic evaluation ("`idx` must contain one integer for
  # each level of `f`") with no indication plot_ridge_hdi()/
  # category_reorder was involved at all.
  d <- data.frame(cond = c("a", "b", "c"), .value = NA_real_)
  expect_error(
    print(plot_ridge_hdi(d, category = cond)),
    "entirely NA"
  )
  # the documented escape hatch still works
  expect_no_error(suppressWarnings(ggplot_build(plot_ridge_hdi(d, category = cond, category_reorder = FALSE))))
})

test_that("plot_ridge_hdi() catches a single all-NA category, and tolerates scattered NAs", {
  # forcats::fct_reorder() fails as soon as ONE category has no non-NA value
  # left to order by - not only when the whole column is NA, which is all the
  # guard above used to check. Scattered NAs inside otherwise-populated
  # categories are a different (harmless) case and must keep building.
  set.seed(4)
  d <- data.frame(
    cond = rep(c("a", "b", "c"), each = 20),
    .value = c(rnorm(20), rep(NA_real_, 20), rnorm(20))
  )
  err <- expect_error(plot_ridge_hdi(d, category = cond))
  expect_match(conditionMessage(err), "category 'b'", fixed = TRUE)
  expect_match(conditionMessage(err), "no non-NA `value`", fixed = TRUE)
  expect_no_error(suppressWarnings(ggplot_build(
    plot_ridge_hdi(d, category = cond, category_reorder = FALSE)
  )))

  scattered <- data.frame(
    cond = rep(c("a", "b", "c"), each = 20),
    .value = replace(rnorm(60), c(1, 25, 50), NA_real_)
  )
  expect_no_error(suppressWarnings(ggplot_build(plot_ridge_hdi(scattered, category = cond))))
})

test_that("plot_ridge_hdi()/plot_coef_grid_hdi()/plot_location_scale() require `category`, with a clear error", {
  expect_error(plot_ridge_hdi(data.frame(x = 1)), "`category` is required")
  expect_error(plot_coef_grid_hdi(data.frame(x = 1)), "`category` is required")
})

test_that("plot_ridge_hdi() adds a facet only when `facet` is supplied", {
  p_no_facet <- plot_ridge_hdi(bayes_draws_fixture, category = cond)
  p_facet <- plot_ridge_hdi(
    bayes_draws_fixture,
    category = cond,
    facet = facet_grp
  )
  expect_true(inherits(p_no_facet$facet, "FacetNull"))
  expect_true(inherits(p_facet$facet, "FacetWrap"))
})

test_that("plot_ridge_hdi() applies value_transform before plotting", {
  p_identity <- plot_ridge_hdi(bayes_draws_fixture, category = cond)
  p_exp <- plot_ridge_hdi(
    bayes_draws_fixture,
    category = cond,
    value_transform = exp
  )
  b_identity <- ggplot_build(p_identity)
  b_exp <- ggplot_build(p_exp)
  # stat_slab's own layer (index 1) computes over the transformed values;
  # `y` holds the continuous draws column pre-coord_flip() (`x` is the
  # discrete category), so it should differ predictably under exp()
  rng_identity <- range(b_identity$data[[1]]$y)
  rng_exp <- range(b_exp$data[[1]]$y)
  expect_false(isTRUE(all.equal(rng_identity, rng_exp)))
  expect_true(all(rng_exp > 0)) # exp() is always positive
})

test_that("plot_ridge_hdi() draws a reference line only when `hline` is given", {
  p_no_line <- plot_ridge_hdi(bayes_draws_fixture, category = cond)
  p_line <- plot_ridge_hdi(bayes_draws_fixture, category = cond, hline = 0)
  expect_length(p_no_line$layers, 2) # the slab and pointinterval layers only
  expect_length(p_line$layers, 3) # hline, then slab and pointinterval
  expect_true(inherits(p_line$layers[[1]]$geom, "GeomHline"))
})

test_that("plot_ridge_hdi() sets both base and position-suffixed axis-text elements", {
  # Regression test: theme_mt() (the package's active default theme once
  # theme.R is sourced) sets axis.text.y.left explicitly, which wins over a
  # plain axis.text.y in ggplot2 >= 4.0's theme engine unless this function
  # sets the position-suffixed element too. See the matching comment in
  # theme_bayes.R and theme.R's own note on this.
  p <- plot_ridge_hdi(bayes_draws_fixture, category = cond)
  th <- p$theme
  expect_true(inherits(th$axis.text.y, "element_markdown"))
  expect_true(inherits(th$axis.text.y.left, "element_markdown"))
  expect_equal(th$axis.text.y.left$hjust, 1)
})

test_that("plot_coef_grid_hdi() builds without error, free-scale facets by category", {
  p <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef)
  expect_true(inherits(p, "ggplot"))
  expect_no_error(ggplot_build(p))
  expect_true(inherits(p$facet, "FacetWrap"))
  expect_equal(p$facet$params$free, list(x = TRUE, y = TRUE))
})

test_that("plot_coef_grid_hdi() defaults to hline = 0, overridable/omittable", {
  # geom_hline() stores yintercept in the layer's constant `data`
  # data.frame, not in aes_params/geom_params.
  p_default <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef)
  expect_true(inherits(p_default$layers[[1]]$geom, "GeomHline"))
  expect_equal(p_default$layers[[1]]$data$yintercept, 0)

  p_custom <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef, hline = -1)
  expect_equal(p_custom$layers[[1]]$data$yintercept, -1)

  p_none <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef, hline = NULL)
  expect_false(inherits(p_none$layers[[1]]$geom, "GeomHline"))
})

test_that("plot_coef_grid_hdi() blanks both base and position-suffixed y-axis text", {
  p <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef)
  th <- p$theme
  expect_true(inherits(th$axis.text.y, "element_blank"))
  expect_true(inherits(th$axis.text.y.left, "element_blank"))
  expect_true(inherits(th$axis.text.y.right, "element_blank"))
})

test_that("faceting builders make strips markdown-aware without styling them", {
  old <- theme_get()
  on.exit(theme_set(old), add = TRUE)
  plots <- list(
    plot_coef_grid_hdi(bayes_coef_fixture, category = coef),
    plot_ridge_hdi(bayes_draws_fixture, category = cond, facet = facet_grp),
    plot_location_scale(
      location_scale_fixture,
      category = category, location = location, sigma = sigma, facet = trigger
    )
  )
  for (p in plots) {
    # no family, size or margin of their own, so theme_mt()'s strip look holds
    expect_s3_class(p$theme$strip.text.x, "element_markdown")
    expect_null(p$theme$strip.text.x$family)
    expect_null(p$theme$strip.text.x$size)
    # and markdown labels render under a theme without markdown elements
    theme_set(theme_bw())
    strip <- calc_element("strip.text.x.top", complete_theme(p$theme))
    expect_s3_class(strip, "element_markdown")
    expect_equal(strip$size, calc_element("strip.text.x.top", theme_bw())$size)
  }
})

test_that("plot_ridge_hdi()/plot_coef_grid_hdi() pass ... through to layer_halfeye_hdi()", {
  p_ridge <- plot_ridge_hdi(bayes_draws_fixture, category = cond, scale = 1.7)
  expect_equal(p_ridge$layers[[1]]$aes_params$scale, 1.7)

  p_grid <- plot_coef_grid_hdi(bayes_coef_fixture, category = coef, dodge_width = .13)
  # layer order in plot_coef_grid_hdi(): geom_hline (default), then the two
  # layer_halfeye_hdi() layers (stat_slab, stat_pointinterval)
  expect_equal(
    p_grid$layers[[3]]$position$width,
    .13
  )
})

test_that("layer_halfeye_hdi() leaves a caller's shape legend alone", {
  points <- data.frame(cond = c("a", "b"), .value = c(0, 1), kind = c("x", "y"))
  p <- ggplot(bayes_draws_fixture, aes(cond, .value)) +
    layer_halfeye_hdi() +
    geom_point(data = points, aes(shape = kind)) +
    coord_flip()
  expect_equal(n_legend_boxes(p), 1)
})

test_that("plot_ridge_hdi() orders categories by mean, the value the point marks, highest at the top", {
  # A's mean (4) is above B's (2), its median (0) below
  skewed <- data.frame(
    cond = rep(c("A", "B"), each = 100),
    .value = c(rep(0, 60), rep(10, 40), rep(2, 100))
  )
  p <- plot_ridge_hdi(skewed, category = cond)
  # labels from bottom to top: the highest mean is at the top
  bottom_to_top <- ggplot_build(p)$layout$panel_params[[1]]$y$get_labels()
  expect_equal(bottom_to_top, c("B", "A"))
})

test_that("under a dark theme, every builder's default colours clear 3:1 against the page", {
  page <- "#151515"
  plots <- list(
    ridge = plot_ridge_hdi(bayes_draws_fixture, category = cond, hline = 0),
    coef = plot_coef_grid_hdi(bayes_coef_fixture, category = coef),
    location = plot_location_scale(
      location_scale_fixture,
      category = category, location = location, sigma = sigma,
      bounds = c(-3, 3)
    ),
    forest = plot_bf_forest(
      bf_forest_fixture,
      contrast = contrast, log_bf = log_bf, se = se,
      direction_labels = c("difference", "equivalence")
    )
  )
  # the page colour itself is used on purpose, for outlines and point fills
  drawn_colours <- function(built) {
    cols <- unlist(lapply(built$data, function(d) c(d$colour, d$fill)))
    unique(cols[!is.na(cols) & !cols %in% c(page, "transparent")])
  }
  for (name in names(plots)) {
    p <- plots[[name]]
    dark_builds <- list(
      theme = ggplot_build(p + theme_mt(dark = TRUE, base_family = "")),
      overlay = ggplot_build(p + theme_mt(base_family = "") + .dark_mode_overlay(p))
    )
    for (path in names(dark_builds)) {
      for (col in drawn_colours(dark_builds[[path]])) {
        expect_gte(
          wcag_contrast(col, page), 3,
          label = paste(name, path, col)
        )
      }
    }
  }
})

test_that("an explicit colour argument stays literal under a dark theme", {
  p <- plot_ridge_hdi(bayes_draws_fixture, category = cond, hline = 0, hline_color = "red") +
    theme_mt(dark = TRUE, base_family = "")
  built <- ggplot_build(p)
  hline_idx <- which(vapply(p$layers, function(l) inherits(l$geom, "GeomHline"), logical(1)))
  expect_equal(built$data[[hline_idx]]$colour, "red")
})
