export const assignmentFilterTypeOptions = [
  { label: 'Include - Apply to devices matching filter', value: 'include' },
  { label: 'Exclude - Apply to devices NOT matching filter', value: 'exclude' },
]

export const normalizeAssignmentFilter = (name, type) => {
  const filterName = typeof name === 'string' ? name.trim() : ''
  if (!filterName) return null
  return {
    AssignmentFilterName: filterName,
    AssignmentFilterType: type === 'exclude' ? 'exclude' : 'include',
  }
}
