import assert from 'node:assert/strict'
import { registerHooks } from 'node:module'
import { test } from 'node:test'

// services.ts needs React Native and Nitro only to call the native side.
const stub = (code: string) => ({
  url: `data:text/javascript,${encodeURIComponent(code)}`,
  shortCircuit: true,
})
registerHooks({
  resolve(specifier, context, next) {
    if (specifier === 'react-native') {
      return stub("export const Platform = { OS: 'ios' }")
    }
    if (specifier === 'react-native-nitro-modules') {
      return stub('export const NitroModules = {}')
    }
    return next(specifier, context)
  },
})
const { pointOfInterestCategory, pointsOfInterestFilter } =
  await import('../src/services.ts')

test('short category names become MapKit raw values', () => {
  assert.equal(pointOfInterestCategory('cafe'), 'MKPOICategoryCafe')
  assert.equal(
    pointOfInterestCategory('visitorCenter'),
    'MKPOICategoryVisitorCenter'
  )
  assert.equal(pointOfInterestCategory('MKPOICategoryZoo'), 'MKPOICategoryZoo')
})

test('the categories MapKit writes in capitals', () => {
  assert.equal(pointOfInterestCategory('atm'), 'MKPOICategoryATM')
  assert.equal(pointOfInterestCategory('evCharger'), 'MKPOICategoryEVCharger')
  assert.equal(pointOfInterestCategory('rvPark'), 'MKPOICategoryRVPark')
  assert.equal(
    pointsOfInterestFilter(['atm', 'cafe']),
    'MKPOICategoryATM,MKPOICategoryCafe'
  )
})
