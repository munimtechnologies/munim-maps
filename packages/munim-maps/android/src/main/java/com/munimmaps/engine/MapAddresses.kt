package com.munimmaps.engine

import com.margelo.nitro.munimmaps.MapAddress

/** A [MapAddress] with the parts Apple's MapKit adds made from the others. */
fun mapAddress(
  name: String,
  street: String,
  city: String,
  region: String,
  postalCode: String,
  country: String,
  countryCode: String,
  formatted: String,
  shortAddress: String,
  fullAddress: String = formatted,
) = MapAddress(
  name, street, city, region, postalCode, country, countryCode, formatted, shortAddress, fullAddress,
  cityWithContext = listOf(city, region).filter { it.isNotEmpty() }.joinToString(", "),
)
