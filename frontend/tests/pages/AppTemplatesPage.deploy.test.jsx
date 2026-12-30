import React from 'react'
import { describe, it, expect, vi, beforeEach } from 'vitest'
import { renderWithProviders } from '../test-utils'
import { api, getResult, postResult } from '../mocks/api-call'

const tableProps = vi.hoisted(() => ({ current: null }))
vi.mock('../../src/api/ApiCall', async () =>
  (await import('../mocks/api-call')).apiCallMock()
)
vi.mock('../../src/components/CippComponents/CippTablePage.jsx', () => ({
  CippTablePage: (props) => {
    tableProps.current = props
    return <div data-testid="table-page-stub" />
  },
}))

import Page from '../../src/pages/endpoint/applications/templates/index.jsx'

const row = { GUID: 'tpl-1', displayName: 'Contoso Template' }
const baseForm = {
  selectedTenants: [
    { value: 'contoso.onmicrosoft.com', addedFields: { customerId: 'c1' } },
  ],
  AssignTo: '',
  customGroup: '',
  excludeGroup: '',
}

const getDeployAction = () => {
  const { unmount } = renderWithProviders(<Page />)
  unmount()
  return tableProps.current.actions.find(
    (action) => action.label === 'Deploy Template'
  )
}

describe('Application Templates page Deploy Template action', () => {
  beforeEach(() => {
    api.get = getResult()
    api.post = postResult()
  })

  it('offers filter override fields that hide under Do Not Assign', () => {
    const action = getDeployAction()
    const filterName = action.fields.find(
      (field) => field.name === 'AssignmentFilterName'
    )
    const filterType = action.fields.find(
      (field) => field.name === 'AssignmentFilterType'
    )

    expect(filterName).toBeDefined()
    expect(filterType).toBeDefined()
    expect(filterName.condition).toEqual({
      field: 'AssignTo',
      compareType: 'isNot',
      compareValue: 'On',
      clearOnHide: false,
    })
    expect(filterType.condition).toEqual(filterName.condition)
    expect(filterType.defaultValue).toBe('include')
  })

  it('omits filter keys when no filter override is entered', () => {
    const action = getDeployAction()

    const data = action.customDataformatter(row, action, baseForm)
    expect(data).toEqual({
      templateId: 'tpl-1',
      selectedTenants: [
        { defaultDomainName: 'contoso.onmicrosoft.com', customerId: 'c1' },
      ],
      AssignTo: '',
      customGroup: '',
      excludeGroup: '',
    })
  })

  it('emits the trimmed filter name and defaults its type to include', () => {
    const action = getDeployAction()

    const data = action.customDataformatter(row, action, {
      ...baseForm,
      AssignmentFilterName: '  Corp Devices  ',
    })
    expect(data).toMatchObject({
      AssignTo: '',
      AssignmentFilterName: 'Corp Devices',
      AssignmentFilterType: 'include',
    })
  })

  it('emits the exclude filter type', () => {
    const action = getDeployAction()

    const data = action.customDataformatter(row, action, {
      ...baseForm,
      AssignmentFilterName: 'Corp Devices',
      AssignmentFilterType: 'exclude',
    })
    expect(data.AssignmentFilterName).toBe('Corp Devices')
    expect(data.AssignmentFilterType).toBe('exclude')
  })

  it('omits the filter when the assignment override is Do Not Assign', () => {
    const action = getDeployAction()

    const data = action.customDataformatter(row, action, {
      ...baseForm,
      AssignTo: 'On',
      AssignmentFilterName: 'Corp Devices',
      AssignmentFilterType: 'exclude',
    })
    expect(data.AssignTo).toBe('On')
    expect(data).not.toHaveProperty('AssignmentFilterName')
    expect(data).not.toHaveProperty('AssignmentFilterType')
  })
})
