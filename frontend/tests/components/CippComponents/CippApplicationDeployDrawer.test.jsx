import React from 'react'
import { describe, it, expect, vi, beforeEach } from 'vitest'
import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { renderWithProviders } from '../../test-utils'

vi.mock('../../../src/api/ApiCall', async () =>
  (await import('../../mocks/api-call')).apiCallMock()
)
import { api, getResult, postResult } from '../../mocks/api-call'

vi.mock('../../../src/components/CippComponents/CippApiResults', () => ({
  CippApiResults: () => null,
}))
vi.mock('../../../src/components/CippComponents/CippOffCanvas', () => ({
  CippOffCanvas: ({ visible, children, footer }) =>
    visible ? (
      <div>
        {children}
        {footer}
      </div>
    ) : null,
}))

import { CippApplicationDeployDrawer } from '../../../src/components/CippComponents/CippApplicationDeployDrawer'

const filterResult = {
  isSuccess: true,
  isFetching: false,
  isLoading: false,
  isError: false,
  data: { pages: [[{ displayName: 'Corporate Devices', id: 'filter-1' }]] },
  fetchNextPage: vi.fn(),
  refetch: vi.fn(),
}
const emptyPageResult = {
  isSuccess: true,
  isFetching: false,
  isLoading: false,
  isError: false,
  data: { pages: [[]] },
  fetchNextPage: vi.fn(),
  refetch: vi.fn(),
}
const templateResult = {
  isSuccess: true,
  isFetching: false,
  isLoading: false,
  isError: false,
  data: {
    pages: [
      [
        {
          GUID: 'tpl-1',
          displayName: 'Tpl',
          Apps: [{ appType: 'win32PackageApp', appName: 'Agent' }],
        },
      ],
    ],
  },
  fetchNextPage: vi.fn(),
  refetch: vi.fn(),
}
let paginatedCalls = []
const tenantList = (tenants) => getResult({ data: tenants })
const oneTenant = tenantList([
  {
    displayName: 'Test tenant',
    defaultDomainName: 'testdomain.com',
    customerId: 'test',
  },
])
const twoTenants = tenantList([
  {
    displayName: 'Test tenant',
    defaultDomainName: 'testdomain.com',
    customerId: 'test',
  },
  {
    displayName: 'Second tenant',
    defaultDomainName: 'seconddomain.com',
    customerId: 'second',
  },
])
const setGet = (tenantResult = oneTenant) => {
  const none = getResult({ isSuccess: false })
  const groups = getResult({ data: { Results: [] } })
  api.get = ({ url }) =>
    url?.startsWith('/api/ListTenants')
      ? tenantResult
      : url === '/api/ListTenantGroups'
        ? groups
        : none
}
const openDrawer = async () => {
  const user = userEvent.setup()
  renderWithProviders(<CippApplicationDeployDrawer />)
  await user.click(screen.getByRole('button', { name: 'Add Application' }))
  await screen.findByText(/Test tenant/)
  return user
}
const pick = async (user, field, option) => {
  await user.click(screen.getByRole('combobox', { name: field }))
  await user.click(await screen.findByRole('option', { name: option }))
}
const deploy = (user) =>
  user.click(screen.getByRole('button', { name: 'Deploy Application' }))
const fillStoreApp = async (user) => {
  await pick(user, 'Select Application Type', 'Store App')
  await user.type(
    screen.getByRole('textbox', { name: 'WinGet Package Identifier' }),
    '9ABC'
  )
  await user.type(
    screen.getByRole('textbox', { name: 'Application Name' }),
    'Notes'
  )
}
const addSecondTenant = async (user) => {
  await user.click(screen.getByRole('combobox', { name: 'Select Tenants' }))
  await user.click(await screen.findByRole('option', { name: /Second tenant/ }))
}
const expectNoTemporaryFilterFields = (data) => {
  expect(data).not.toHaveProperty('assignmentFilter')
  expect(data).not.toHaveProperty('assignmentFilterName')
  expect(data).not.toHaveProperty('assignmentFilterType')
}

describe('CippApplicationDeployDrawer', () => {
  beforeEach(() => {
    paginatedCalls = []
    setGet()
    api.paginated = (opts) => {
      paginatedCalls.push(opts)
      if (opts?.url === '/api/ListAssignmentFilters') return filterResult
      if (opts?.url === '/api/ListAppTemplates') return templateResult
      return emptyPageResult
    }
    api.post = postResult()
  })

  it('asks for the application type instead of posting to no endpoint', async () => {
    const user = await openDrawer()
    await deploy(user)

    expect(
      await screen.findByText('Please select an application type')
    ).toBeInTheDocument()
    expect(api.post.mutate).not.toHaveBeenCalled()
  }, 30000)

  it('does not queue a store app without a package, and does once it is filled in', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Store App')
    await deploy(user)

    expect(
      await screen.findByText('Package Identifier is required')
    ).toBeInTheDocument()
    expect(screen.getByText('Application Name is required')).toBeInTheDocument()
    expect(api.post.mutate).not.toHaveBeenCalled()

    await user.type(
      screen.getByRole('textbox', { name: 'WinGet Package Identifier' }),
      '9ABC'
    )
    await user.type(
      screen.getByRole('textbox', { name: 'Application Name' }),
      'Notes'
    )
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    expect(api.post.mutate.mock.calls[0][0]).toMatchObject({
      url: '/api/AddStoreApp',
      data: {
        packagename: '9ABC',
        applicationName: 'Notes',
        selectedTenants: [
          { defaultDomainName: 'testdomain.com', customerId: 'test' },
        ],
      },
    })
  }, 60000)

  // the backend installs Stable when no channel is sent
  it('deploys Edge without a channel or filter', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Edge')
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const call = api.post.mutate.mock.calls[0][0]
    expect(call.url).toBe('/api/AddEdgeApp')
    expect(call.data).not.toHaveProperty('AssignmentFilterName')
    expect(call.data).not.toHaveProperty('AssignmentFilterType')
    expectNoTemporaryFilterFields(call.data)
  }, 30000)

  it('sends the selected filter and exclude mode for a single tenant', async () => {
    const user = await openDrawer()
    await fillStoreApp(user)
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await user.click(
      screen.getByRole('radio', {
        name: 'Exclude - Apply to devices NOT matching filter',
      })
    )
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data.AssignmentFilterName).toBe('Corporate Devices')
    expect(data.AssignmentFilterType).toBe('exclude')
    expectNoTemporaryFilterFields(data)
    const filterCall = paginatedCalls.find(
      (call) => call.url === '/api/ListAssignmentFilters'
    )
    expect(filterCall.data.tenantFilter).toBe('testdomain.com')
    expect(filterCall.queryKey).toContain('testdomain.com')
  }, 60000)

  it('sends allLicensedUsers when assigning to all users', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Edge')
    await user.click(screen.getByRole('radio', { name: 'Assign to All Users' }))
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data.AssignTo).toBe('allLicensedUsers')
    expect(data.AssignmentFilterName).toBe('Corporate Devices')
    expect(data.AssignmentFilterType).toBe('include')
  }, 60000)

  it('defaults the filter mode to include', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Edge')
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data.AssignmentFilterName).toBe('Corporate Devices')
    expect(data.AssignmentFilterType).toBe('include')
  }, 30000)

  it('uses the filter name text field for multiple tenants', async () => {
    setGet(twoTenants)
    const user = await openDrawer()
    await addSecondTenant(user)
    await fillStoreApp(user)
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await user.type(
      screen.getByRole('textbox', {
        name: 'Assignment Filter Name (Optional)',
      }),
      'Corporate*'
    )
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data.AssignmentFilterName).toBe('Corporate*')
    expect(data.AssignmentFilterType).toBe('include')
    expectNoTemporaryFilterFields(data)
  }, 60000)

  it('clears a picked filter when switching from one tenant to multiple tenants', async () => {
    setGet(twoTenants)
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Edge')
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await addSecondTenant(user)
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data).not.toHaveProperty('AssignmentFilterName')
    expect(data).not.toHaveProperty('AssignmentFilterType')
    expectNoTemporaryFilterFields(data)
  }, 60000)

  it('omits the filter when assigned to Do Not Assign', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Edge')
    await user.click(
      screen.getByRole('radio', { name: 'Assign to All Devices' })
    )
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await user.click(screen.getByRole('radio', { name: 'Do Not Assign' }))
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const data = api.post.mutate.mock.calls[0][0].data
    expect(data.AssignTo).toBe('On')
    expect(data).not.toHaveProperty('AssignmentFilterName')
    expect(data).not.toHaveProperty('AssignmentFilterType')
    expectNoTemporaryFilterFields(data)
  }, 60000)

  it('sends the filter override to a package app template without an AssignTo override', async () => {
    const user = await openDrawer()
    await pick(
      user,
      'Select Application Type',
      'Win32 App (from an application template)'
    )
    expect(
      await screen.findByText(
        /Leave blank to keep the filter saved in the template/
      )
    ).toBeInTheDocument()
    await pick(user, 'Application from a template', 'Agent (Tpl)')
    await pick(user, 'Assignment Filter (Optional)', 'Corporate Devices')
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    const call = api.post.mutate.mock.calls[0][0]
    expect(call.url).toBe('/api/ExecDeployAppTemplate')
    expect(call.data).toMatchObject({
      templateId: 'tpl-1',
      appName: 'Agent',
      AssignmentFilterName: 'Corporate Devices',
      AssignmentFilterType: 'include',
    })
    expectNoTemporaryFilterFields(call.data)
  }, 60000)

  it('deploys Office from custom XML without the options that XML replaces', async () => {
    const user = await openDrawer()
    await pick(user, 'Select Application Type', 'Microsoft Office')
    await deploy(user)
    expect(
      await screen.findByText('Please select an update channel')
    ).toBeInTheDocument()
    expect(api.post.mutate).not.toHaveBeenCalled()

    await user.click(screen.getByRole('switch', { name: /Use Custom XML/ }))
    await user.click(
      await screen.findByRole('textbox', {
        name: /Custom Office Configuration XML/,
      })
    )
    await user.paste('<Configuration />')
    await deploy(user)

    await waitFor(() => expect(api.post.mutate).toHaveBeenCalledTimes(1))
    expect(api.post.mutate.mock.calls[0][0].url).toBe('/api/AddOfficeApp')
  }, 60000)
})
