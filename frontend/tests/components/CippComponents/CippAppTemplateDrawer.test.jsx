import React from 'react'
import { describe, it, expect, vi, beforeEach } from 'vitest'
import { act, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { renderWithProviders } from '../../test-utils'

const state = vi.hoisted(() => ({
  fields: {},
  mutate: vi.fn(),
  getResult: { isSuccess: false, data: undefined },
}))

vi.mock('../../../src/api/ApiCall', async (importOriginal) => {
  const actual = await importOriginal()
  return {
    ...actual,
    ApiGetCall: () => state.getResult,
    ApiPostCall: () => ({
      mutate: state.mutate,
      mutateAsync: vi.fn(),
      isPending: false,
      isSuccess: false,
      reset: vi.fn(),
    }),
  }
})
vi.mock('../../../src/components/CippComponents/CippFormComponent', () => ({
  default: (props) => {
    state.fields[props.name] = props
    return null
  },
}))
vi.mock('../../../src/components/CippComponents/CippOffCanvas', () => ({
  CippOffCanvas: ({ children, footer }) => (
    <div>
      {children}
      {footer}
    </div>
  ),
}))
vi.mock('../../../src/components/CippComponents/CippApiResults', () => ({
  CippApiResults: () => null,
}))
vi.mock('../../../src/components/CippComponents/CippAppPackageFields', () => ({
  CippAppPackageFields: () => null,
}))
vi.mock(
  '../../../src/components/CippComponents/CippMacAppPackageFields',
  () => ({
    CippMacAppPackageFields: () => null,
  })
)

import { CippAppTemplateDrawer } from '../../../src/components/CippComponents/CippAppTemplateDrawer'

const templateResult = (config) => ({
  isSuccess: true,
  data: [
    {
      GUID: 'tpl-1',
      displayName: 'Existing Template',
      description: '',
      Apps: [
        {
          appType: 'StoreApp',
          appName: 'Contoso App',
          config: JSON.stringify(config),
        },
      ],
    },
  ],
})

const setCreateFields = (formControl, values) => {
  act(() => {
    Object.entries(values).forEach(([key, value]) =>
      formControl.setValue(key, value)
    )
  })
}

const saveTemplate = async (
  user,
  buttonName = /Save Template \(1 app\)|Update Template \(1 app\)/
) => {
  await user.click(await screen.findByRole('button', { name: buttonName }))
  await waitFor(() => expect(state.mutate).toHaveBeenCalledTimes(1))
  return state.mutate.mock.calls[0][0].data
}

describe('CippAppTemplateDrawer assignment filters', () => {
  beforeEach(() => {
    state.fields = {}
    state.mutate = vi.fn()
    state.getResult = { isSuccess: false, data: undefined }
  })

  it('normalizes the filter before saving a new template app', async () => {
    const user = userEvent.setup()
    renderWithProviders(<CippAppTemplateDrawer />)
    const formControl = state.fields.appType.formControl
    const templateControl = state.fields.templateName.formControl

    expect(state.fields.AssignmentFilterName).toBeUndefined()
    setCreateFields(formControl, {
      appType: { label: 'Store App', value: 'StoreApp' },
    })
    await waitFor(() => expect(state.fields.AssignmentFilterType).toBeDefined())
    expect(state.fields.AssignmentFilterType.defaultValue).toBe('include')
    setCreateFields(formControl, {
      applicationName: 'Contoso App',
      packagename: 'Contoso.App',
      AssignTo: 'AllDevices',
      AssignmentFilterName: '  Corp Devices  ',
      AssignmentFilterType: 'exclude',
    })
    setCreateFields(templateControl, { templateName: 'My Template' })

    await user.click(
      await screen.findByRole('button', { name: 'Add App to Template' })
    )
    const payload = await saveTemplate(user)
    const config = JSON.parse(payload.apps[0].config)

    expect(payload.displayName).toBe('My Template')
    expect(config.AssignmentFilterName).toBe('Corp Devices')
    expect(config.AssignmentFilterType).toBe('exclude')
  })

  it('omits the filter keys when no filter name is entered', async () => {
    const user = userEvent.setup()
    renderWithProviders(<CippAppTemplateDrawer />)
    const formControl = state.fields.appType.formControl
    const templateControl = state.fields.templateName.formControl

    setCreateFields(formControl, {
      appType: { label: 'Store App', value: 'StoreApp' },
      applicationName: 'Contoso App',
      packagename: 'Contoso.App',
      AssignTo: 'AllDevices',
      AssignmentFilterName: '   ',
      AssignmentFilterType: 'exclude',
    })
    setCreateFields(templateControl, { templateName: 'My Template' })

    await user.click(
      await screen.findByRole('button', { name: 'Add App to Template' })
    )
    const payload = await saveTemplate(user)
    const config = JSON.parse(payload.apps[0].config)

    expect(config).not.toHaveProperty('AssignmentFilterName')
    expect(config).not.toHaveProperty('AssignmentFilterType')
  })

  it('omits the filter keys when the app is not assigned', async () => {
    const user = userEvent.setup()
    renderWithProviders(<CippAppTemplateDrawer />)
    const formControl = state.fields.appType.formControl
    const templateControl = state.fields.templateName.formControl

    setCreateFields(formControl, {
      appType: { label: 'Store App', value: 'StoreApp' },
      applicationName: 'Contoso App',
      packagename: 'Contoso.App',
      AssignTo: 'AllDevices',
      AssignmentFilterName: 'Corp Devices',
      AssignmentFilterType: 'exclude',
    })
    setCreateFields(formControl, { AssignTo: 'On' })
    setCreateFields(templateControl, { templateName: 'My Template' })

    await user.click(
      await screen.findByRole('button', { name: 'Add App to Template' })
    )
    const payload = await saveTemplate(user)
    const config = JSON.parse(payload.apps[0].config)

    expect(config).not.toHaveProperty('AssignmentFilterName')
    expect(config).not.toHaveProperty('AssignmentFilterType')
  })

  it('preserves the filter when editing and saving an existing template app', async () => {
    state.getResult = templateResult({
      applicationName: 'Contoso App',
      packagename: 'Contoso.App',
      AssignTo: 'AllDevices',
      AssignmentFilterName: 'Corp Devices',
      AssignmentFilterType: 'exclude',
    })
    const user = userEvent.setup()
    renderWithProviders(
      <CippAppTemplateDrawer
        editData={{ GUID: 'tpl-1' }}
        open={true}
        onClose={() => {}}
      />
    )

    await user.click(
      await screen.findByRole('button', { name: 'Edit Contoso App' })
    )
    const formControl = state.fields.appType.formControl
    await waitFor(() => {
      expect(formControl.getValues('AssignmentFilterName')).toBe('Corp Devices')
      expect(formControl.getValues('AssignmentFilterType')).toBe('exclude')
    })
    const payload = await saveTemplate(user)
    const config = JSON.parse(payload.apps[0].config)

    expect(payload.GUID).toBe('tpl-1')
    expect(config.AssignmentFilterName).toBe('Corp Devices')
    expect(config.AssignmentFilterType).toBe('exclude')
  })

  it('defaults a missing filter type to include when editing an older config', async () => {
    state.getResult = templateResult({
      applicationName: 'Contoso App',
      packagename: 'Contoso.App',
      AssignTo: 'AllDevices',
      AssignmentFilterName: 'Corp Devices',
    })
    const user = userEvent.setup()
    renderWithProviders(
      <CippAppTemplateDrawer
        editData={{ GUID: 'tpl-1' }}
        open={true}
        onClose={() => {}}
      />
    )

    await user.click(
      await screen.findByRole('button', { name: 'Edit Contoso App' })
    )
    const formControl = state.fields.appType.formControl
    await waitFor(() =>
      expect(formControl.getValues('AssignmentFilterType')).toBe('include')
    )
    const payload = await saveTemplate(user)
    const config = JSON.parse(payload.apps[0].config)

    expect(config.AssignmentFilterName).toBe('Corp Devices')
    expect(config.AssignmentFilterType).toBe('include')
  })
})
