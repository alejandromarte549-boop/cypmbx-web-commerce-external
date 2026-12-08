import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { hydrateIcons, icon } from './design-system/icons'
import { toast } from './ui'
import './customers.css'

type CustomerRow = {
  party_id: string
  display_name: string
  party_type: 'PERSON' | 'ORGANIZATION'
  status: string
  customer_number: string | null
  primary_phone: string | null
  primary_email: string | null
  masked_identifier: string | null
  updated_at: string | null
  version_no: number
}

type Contact = {
  id: string
  contact_type: 'PHONE' | 'EMAIL'
  display_value: string
  label: string | null
  is_primary: boolean
  is_whatsapp: boolean
  status: string
  verified_at: string | null
  version_no: number
}

type Address = {
  id: string
  address_type: string
  label: string | null
  line1: string
  line2: string | null
  sector: string | null
  city: string | null
  region: string | null
  country_code: string
  postal_code: string | null
  is_primary: boolean
  validation_status: string
  status: string
  version_no: number
}

type CustomerDetail = {
  party: {
    id: string
    party_type: 'PERSON' | 'ORGANIZATION'
    display_name: string
    status: string
    created_at: string
    updated_at: string | null
    version_no: number
  }
  profile: {
    id: string
    business_unit_id: string
    customer_number: string | null
    status: string
    customer_since: string | null
    version_no: number
  }
  person: null | {
    first_name: string
    middle_name: string | null
    last_name: string
    second_last_name: string | null
    preferred_name: string | null
    birth_date: string | null
    nationality_code: string | null
    version_no: number
  }
  organization: null | {
    legal_name: string
    trade_name: string | null
    organization_type: string | null
    country_code: string | null
    version_no: number
  }
  identifiers: Array<{ id: string; identifier_type: string; masked_value: string; is_primary: boolean; status: string; verified_at: string | null }>
  contacts: Contact[]
  addresses: Address[]
}

function escapeHtml(value: unknown) {
  return String(value ?? '').replace(/[&<>"']/g, (char) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]!)
}

function errorMessage(error: unknown) {
  if (error instanceof Error && error.message) return error.message
  if (typeof error === 'string') return error
  if (error && typeof error === 'object') {
    const record = error as Record<string, unknown>
    const parts = ['message', 'details', 'hint', 'code']
      .map((key) => record[key])
      .filter((value): value is string => typeof value === 'string' && value.trim().length > 0)
    if (parts.length) return parts.join(' · ')
  }
  return 'No fue posible completar la operación.'
}

function statusBadge(status: string) {
  const css = status === 'ACTIVE' ? 'cyp-badge--success' : status === 'INACTIVE' ? 'cyp-badge--warning' : 'cyp-badge--info'
  const label = status === 'ACTIVE' ? 'Activo' : status === 'INACTIVE' ? 'Inactivo' : status === 'ARCHIVED' ? 'Archivado' : status
  return `<span class="cyp-badge ${css}">${escapeHtml(label)}</span>`
}

async function rpc<T>(client: SupabaseClient, name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.schema('api').rpc(name, args)
  if (error) throw new Error(errorMessage(error))
  return data as T
}

function permission(context: OperatorContext, code: string) {
  return context.permissionCodes.has(code)
}

function openModal(title: string, body: string, submitLabel: string, onSubmit: (data: FormData) => Promise<void>) {
  document.querySelector('#customer-modal-root')?.remove()
  const root = document.createElement('div')
  root.id = 'customer-modal-root'
  root.className = 'customer-modal-backdrop'
  root.innerHTML = `
    <section class="customer-modal" role="dialog" aria-modal="true" aria-labelledby="customer-modal-title">
      <div class="customer-modal__head"><div><p class="eyebrow">CLIENTES</p><h3 id="customer-modal-title">${escapeHtml(title)}</h3></div><button type="button" class="customer-modal__close" aria-label="Cerrar">×</button></div>
      <form id="customer-modal-form">
        <div class="customer-modal__body">${body}</div>
        <p class="form-error" id="customer-modal-error"></p>
        <div class="customer-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-cancel>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">${escapeHtml(submitLabel)}</button></div>
      </form>
    </section>`
  document.body.append(root)
  const close = () => root.remove()
  root.querySelector('.customer-modal__close')?.addEventListener('click', close)
  root.querySelector('[data-cancel]')?.addEventListener('click', close)
  root.addEventListener('click', (event) => { if (event.target === root) close() })
  const form = root.querySelector<HTMLFormElement>('#customer-modal-form')!
  form.addEventListener('submit', async (event) => {
    event.preventDefault()
    const button = form.querySelector<HTMLButtonElement>('button[type=submit]')!
    const errorNode = form.querySelector<HTMLParagraphElement>('#customer-modal-error')!
    button.disabled = true
    errorNode.textContent = ''
    try {
      await onSubmit(new FormData(form))
      close()
    } catch (error) {
      errorNode.textContent = errorMessage(error)
    } finally {
      button.disabled = false
    }
  })
}

export async function renderCustomerModule(root: HTMLElement, client: SupabaseClient, context: OperatorContext) {
  const units = context.businessUnits
  const canCreate = permission(context, 'CUSTOMER.CREATE')
  const canUpdate = permission(context, 'CUSTOMER.UPDATE')
  let businessUnitId = units[0]?.id ?? ''
  let selectedPartyId: string | null = null
  let rows: CustomerRow[] = []
  let detail: CustomerDetail | null = null

  root.innerHTML = `
    <div class="customer-page">
      <div class="cyp-page-heading customer-heading">
        <div>
          <div class="cyp-page-heading__title"><span class="cyp-page-heading__slash" aria-hidden="true"></span><h2>Clientes</h2></div>
          <p>Personas y organizaciones sobre el maestro Customer / Party de CYPMBX.</p>
        </div>
        ${canCreate ? `<button class="cyp-button cyp-button--operational" id="customer-new">${icon('plus')}<span>Nuevo cliente</span></button>` : ''}
      </div>

      <section class="cyp-card customer-toolbar">
        <label class="customer-control customer-control--wide"><span>Buscar</span><div class="customer-search">${icon('search')}<input id="customer-query" class="cyp-input" type="search" placeholder="Nombre, teléfono, correo, número o identificación" /></div></label>
        <label class="customer-control"><span>Unidad</span><select id="customer-unit" class="cyp-select">${units.map((u) => `<option value="${escapeHtml(u.id)}">${escapeHtml(u.name)}</option>`).join('')}</select></label>
        <label class="customer-control"><span>Tipo</span><select id="customer-type" class="cyp-select"><option value="">Todos</option><option value="PERSON">Persona</option><option value="ORGANIZATION">Organización</option></select></label>
        <label class="customer-control"><span>Estado</span><select id="customer-status" class="cyp-select"><option value="ACTIVE">Activos</option><option value="INACTIVE">Inactivos</option><option value="">Todos</option></select></label>
      </section>

      <div class="customer-workspace">
        <section class="cyp-card customer-list-card">
          <div class="cyp-section-head"><div><h3>Directorio de clientes</h3><p id="customer-count">Cargando…</p></div></div>
          <div id="customer-list" class="customer-list"><div class="customer-loading">Cargando clientes…</div></div>
        </section>
        <aside class="cyp-card customer-detail-card" id="customer-detail"><div class="customer-empty-detail">${icon('user-round')}<strong>Selecciona un cliente</strong><span>Consulta datos generales, contactos y direcciones.</span></div></aside>
      </div>
    </div>`
  hydrateIcons(root)

  const listNode = root.querySelector<HTMLElement>('#customer-list')!
  const detailNode = root.querySelector<HTMLElement>('#customer-detail')!
  const countNode = root.querySelector<HTMLElement>('#customer-count')!
  const queryNode = root.querySelector<HTMLInputElement>('#customer-query')!
  const unitNode = root.querySelector<HTMLSelectElement>('#customer-unit')!
  const typeNode = root.querySelector<HTMLSelectElement>('#customer-type')!
  const statusNode = root.querySelector<HTMLSelectElement>('#customer-status')!

  if (!businessUnitId) {
    listNode.innerHTML = '<div class="customer-empty-list"><strong>Sin unidad autorizada</strong><span>Tu cuenta no tiene una unidad de negocio disponible para consultar clientes.</span></div>'
    countNode.textContent = '0 clientes'
    return
  }

  async function loadList() {
    listNode.innerHTML = '<div class="customer-loading">Cargando clientes…</div>'
    try {
      rows = await rpc<CustomerRow[]>(client, 'customer_list', {
        p_business_unit_id: businessUnitId,
        p_query: queryNode.value.trim() || null,
        p_status: statusNode.value || null,
        p_party_type: typeNode.value || null,
        p_limit: 100,
        p_offset: 0,
      }) ?? []
      countNode.textContent = `${rows.length} cliente${rows.length === 1 ? '' : 's'}`
      if (!rows.length) {
        listNode.innerHTML = '<div class="customer-empty-list"><strong>Sin resultados</strong><span>No hay clientes que coincidan con los filtros actuales.</span></div>'
        return
      }
      listNode.innerHTML = `<div class="cyp-table-wrap"><table class="cyp-table customer-table"><thead><tr><th>Cliente</th><th>Tipo</th><th>Contacto</th><th>Estado</th></tr></thead><tbody>${rows.map((row) => `<tr data-party-id="${escapeHtml(row.party_id)}" class="${row.party_id === selectedPartyId ? 'is-selected' : ''}"><td><strong>${escapeHtml(row.display_name)}</strong><span>${escapeHtml(row.customer_number ?? row.masked_identifier ?? 'Sin número asignado')}</span></td><td>${row.party_type === 'PERSON' ? 'Persona' : 'Organización'}</td><td><span>${escapeHtml(row.primary_phone ?? '—')}</span><span>${escapeHtml(row.primary_email ?? '')}</span></td><td>${statusBadge(row.status)}</td></tr>`).join('')}</tbody></table></div>`
      listNode.querySelectorAll<HTMLTableRowElement>('[data-party-id]').forEach((row) => row.addEventListener('click', async () => {
        selectedPartyId = row.dataset.partyId ?? null
        await loadDetail()
        await loadList()
      }))
    } catch (error) {
      listNode.innerHTML = `<div class="cyp-alert cyp-alert--critical"><strong>No fue posible cargar clientes.</strong><div>${escapeHtml(errorMessage(error))}</div></div>`
      countNode.textContent = 'Error de carga'
    }
  }

  async function loadDetail() {
    if (!selectedPartyId) return
    detailNode.innerHTML = '<div class="customer-loading">Cargando detalle…</div>'
    try {
      detail = await rpc<CustomerDetail>(client, 'customer_detail', { p_party_id: selectedPartyId, p_business_unit_id: businessUnitId })
      const party = detail.party
      const subtype = party.party_type === 'PERSON' ? detail.person : detail.organization
      const subtitle = party.party_type === 'PERSON'
        ? [detail.person?.preferred_name, detail.person?.nationality_code].filter(Boolean).join(' · ')
        : [detail.organization?.legal_name, detail.organization?.organization_type].filter(Boolean).join(' · ')
      detailNode.innerHTML = `
        <div class="customer-detail__head"><div class="customer-avatar">${icon(party.party_type === 'PERSON' ? 'user-round' : 'users')}</div><div><p class="eyebrow">${party.party_type === 'PERSON' ? 'PERSONA' : 'ORGANIZACIÓN'}</p><h3>${escapeHtml(party.display_name)}</h3><p>${escapeHtml(subtitle || 'Cliente CYPMBX')}</p></div>${statusBadge(party.status)}</div>
        <div class="customer-detail__actions">${canUpdate ? '<button class="cyp-button cyp-button--secondary" id="customer-edit">Editar cliente</button>' : ''}</div>
        <dl class="customer-facts"><div><dt>Número cliente</dt><dd>${escapeHtml(detail.profile.customer_number ?? 'Pendiente de numeración')}</dd></div><div><dt>Desde</dt><dd>${escapeHtml(detail.profile.customer_since ? new Date(detail.profile.customer_since).toLocaleDateString('es-DO') : '—')}</dd></div>${party.party_type === 'PERSON' ? `<div><dt>Nombre legal</dt><dd>${escapeHtml([detail.person?.first_name,detail.person?.middle_name,detail.person?.last_name,detail.person?.second_last_name].filter(Boolean).join(' '))}</dd></div><div><dt>Nacimiento</dt><dd>${escapeHtml(detail.person?.birth_date ?? '—')}</dd></div>` : `<div><dt>Razón social</dt><dd>${escapeHtml(detail.organization?.legal_name ?? '—')}</dd></div><div><dt>País</dt><dd>${escapeHtml(detail.organization?.country_code ?? '—')}</dd></div>`}</dl>

        <section class="customer-detail-section"><div class="customer-detail-section__head"><div><h4>Contactos</h4><span>Teléfonos y correos</span></div>${canUpdate ? '<button class="customer-text-action" id="contact-new">+ Agregar</button>' : ''}</div><div class="customer-stack">${detail.contacts.length ? detail.contacts.map((contact) => `<button class="customer-record" data-contact-id="${escapeHtml(contact.id)}"><div><strong>${escapeHtml(contact.display_value)}</strong><span>${escapeHtml(contact.label ?? (contact.contact_type === 'PHONE' ? 'Teléfono' : 'Correo'))}${contact.is_whatsapp ? ' · WhatsApp' : ''}</span></div><div>${contact.is_primary ? '<span class="cyp-badge cyp-badge--info">Principal</span>' : ''}</div></button>`).join('') : '<div class="customer-record-empty">Sin contactos registrados.</div>'}</div></section>

        <section class="customer-detail-section"><div class="customer-detail-section__head"><div><h4>Direcciones</h4><span>Ubicaciones registradas</span></div>${canUpdate ? '<button class="customer-text-action" id="address-new">+ Agregar</button>' : ''}</div><div class="customer-stack">${detail.addresses.length ? detail.addresses.map((address) => `<button class="customer-record" data-address-id="${escapeHtml(address.id)}"><div><strong>${escapeHtml(address.label ?? address.address_type)}</strong><span>${escapeHtml([address.line1,address.sector,address.city,address.region].filter(Boolean).join(', '))}</span></div><div>${address.is_primary ? '<span class="cyp-badge cyp-badge--info">Principal</span>' : ''}</div></button>`).join('') : '<div class="customer-record-empty">Sin direcciones registradas.</div>'}</div></section>

        ${detail.identifiers.length ? `<section class="customer-detail-section"><div class="customer-detail-section__head"><div><h4>Identificación</h4><span>Solo valores protegidos / enmascarados</span></div></div><div class="customer-stack">${detail.identifiers.map((item) => `<div class="customer-record customer-record--static"><div><strong>${escapeHtml(item.masked_value)}</strong><span>${escapeHtml(item.identifier_type)}</span></div>${item.verified_at ? '<span class="cyp-badge cyp-badge--success">Verificada</span>' : ''}</div>`).join('')}</div></section>` : ''}`
      hydrateIcons(detailNode)
      detailNode.querySelector('#customer-edit')?.addEventListener('click', () => openCustomerForm(detail!))
      detailNode.querySelector('#contact-new')?.addEventListener('click', () => openContactForm(null))
      detailNode.querySelectorAll<HTMLElement>('[data-contact-id]').forEach((node) => node.addEventListener('click', () => openContactForm(detail!.contacts.find((c) => c.id === node.dataset.contactId) ?? null)))
      detailNode.querySelector('#address-new')?.addEventListener('click', () => openAddressForm(null))
      detailNode.querySelectorAll<HTMLElement>('[data-address-id]').forEach((node) => node.addEventListener('click', () => openAddressForm(detail!.addresses.find((a) => a.id === node.dataset.addressId) ?? null)))
      void subtype
    } catch (error) {
      detailNode.innerHTML = `<div class="cyp-alert cyp-alert--critical"><strong>No fue posible cargar el detalle.</strong><div>${escapeHtml(errorMessage(error))}</div></div>`
    }
  }

  function openCustomerForm(current: CustomerDetail | null = null) {
    const partyType = current?.party.party_type ?? 'PERSON'
    const person = current?.person
    const org = current?.organization
    openModal(current ? 'Editar cliente' : 'Nuevo cliente', `
      ${current ? `<input type="hidden" name="party_type" value="${partyType}" />` : `<label class="cyp-field cyp-field--full"><span>Tipo de cliente</span><select class="cyp-select" name="party_type" id="party-type"><option value="PERSON">Persona</option><option value="ORGANIZATION">Organización</option></select></label>`}
      <div id="person-fields" class="customer-form-grid" ${partyType === 'ORGANIZATION' ? 'hidden' : ''}>
        <label class="cyp-field"><span>Nombres *</span><input class="cyp-input" name="first_name" value="${escapeHtml(person?.first_name ?? '')}" /></label><label class="cyp-field"><span>Segundo nombre</span><input class="cyp-input" name="middle_name" value="${escapeHtml(person?.middle_name ?? '')}" /></label>
        <label class="cyp-field"><span>Apellidos *</span><input class="cyp-input" name="last_name" value="${escapeHtml(person?.last_name ?? '')}" /></label><label class="cyp-field"><span>Segundo apellido</span><input class="cyp-input" name="second_last_name" value="${escapeHtml(person?.second_last_name ?? '')}" /></label>
        <label class="cyp-field"><span>Nombre preferido</span><input class="cyp-input" name="preferred_name" value="${escapeHtml(person?.preferred_name ?? '')}" /></label><label class="cyp-field"><span>Fecha de nacimiento</span><input class="cyp-input" type="date" name="birth_date" value="${escapeHtml(person?.birth_date ?? '')}" /></label>
        <label class="cyp-field"><span>Nacionalidad (ISO-2)</span><input class="cyp-input" name="nationality_code" maxlength="2" value="${escapeHtml(person?.nationality_code ?? 'DO')}" /></label>
      </div>
      <div id="organization-fields" class="customer-form-grid" ${partyType === 'PERSON' ? 'hidden' : ''}>
        <label class="cyp-field cyp-field--full"><span>Razón social *</span><input class="cyp-input" name="legal_name" value="${escapeHtml(org?.legal_name ?? '')}" /></label><label class="cyp-field"><span>Nombre comercial</span><input class="cyp-input" name="trade_name" value="${escapeHtml(org?.trade_name ?? '')}" /></label><label class="cyp-field"><span>Tipo de organización</span><input class="cyp-input" name="organization_type" value="${escapeHtml(org?.organization_type ?? '')}" /></label><label class="cyp-field"><span>País (ISO-2)</span><input class="cyp-input" name="country_code" maxlength="2" value="${escapeHtml(org?.country_code ?? 'DO')}" /></label>
      </div>
      ${current ? `<label class="cyp-field cyp-field--full"><span>Estado</span><select class="cyp-select" name="status"><option value="ACTIVE" ${current.party.status === 'ACTIVE' ? 'selected' : ''}>Activo</option><option value="INACTIVE" ${current.party.status === 'INACTIVE' ? 'selected' : ''}>Inactivo</option><option value="ARCHIVED" ${current.party.status === 'ARCHIVED' ? 'selected' : ''}>Archivado</option></select></label>` : ''}
    `, current ? 'Guardar cambios' : 'Crear cliente', async (data) => {
      const type = String(data.get('party_type') || partyType)
      if (type === 'PERSON') {
        const args = {
          p_business_unit_id: businessUnitId,
          p_first_name: String(data.get('first_name') ?? ''),
          p_last_name: String(data.get('last_name') ?? ''),
          p_middle_name: String(data.get('middle_name') ?? '') || null,
          p_second_last_name: String(data.get('second_last_name') ?? '') || null,
          p_preferred_name: String(data.get('preferred_name') ?? '') || null,
          p_birth_date: String(data.get('birth_date') ?? '') || null,
          p_nationality_code: String(data.get('nationality_code') ?? '') || null,
        }
        if (current) await rpc(client, 'customer_update_person', { p_party_id: current.party.id, p_expected_version_no: current.party.version_no, p_status: String(data.get('status') ?? 'ACTIVE'), ...args })
        else selectedPartyId = await rpc<string>(client, 'customer_create_person', args)
      } else {
        const args = {
          p_business_unit_id: businessUnitId,
          p_legal_name: String(data.get('legal_name') ?? ''),
          p_trade_name: String(data.get('trade_name') ?? '') || null,
          p_organization_type: String(data.get('organization_type') ?? '') || null,
          p_country_code: String(data.get('country_code') ?? '') || null,
        }
        if (current) await rpc(client, 'customer_update_organization', { p_party_id: current.party.id, p_expected_version_no: current.party.version_no, p_status: String(data.get('status') ?? 'ACTIVE'), ...args })
        else selectedPartyId = await rpc<string>(client, 'customer_create_organization', args)
      }
      toast(current ? 'Cliente actualizado.' : 'Cliente creado.', 'success')
      await loadList()
      if (selectedPartyId) await loadDetail()
    })
    const typeSelect = document.querySelector<HTMLSelectElement>('#party-type')
    typeSelect?.addEventListener('change', () => {
      document.querySelector<HTMLElement>('#person-fields')!.hidden = typeSelect.value !== 'PERSON'
      document.querySelector<HTMLElement>('#organization-fields')!.hidden = typeSelect.value !== 'ORGANIZATION'
    })
  }

  function openContactForm(current: Contact | null) {
    if (!detail) return
    openModal(current ? 'Editar contacto' : 'Agregar contacto', `
      <div class="customer-form-grid"><label class="cyp-field"><span>Tipo</span><select class="cyp-select" name="contact_type"><option value="PHONE" ${current?.contact_type === 'PHONE' ? 'selected' : ''}>Teléfono</option><option value="EMAIL" ${current?.contact_type === 'EMAIL' ? 'selected' : ''}>Correo</option></select></label><label class="cyp-field"><span>Etiqueta</span><input class="cyp-input" name="label" value="${escapeHtml(current?.label ?? '')}" placeholder="Móvil, Trabajo, Personal…" /></label><label class="cyp-field cyp-field--full"><span>Valor *</span><input class="cyp-input" name="display_value" value="${escapeHtml(current?.display_value ?? '')}" /></label><label class="customer-check"><input type="checkbox" name="is_primary" ${current?.is_primary ? 'checked' : ''}/> Principal</label><label class="customer-check"><input type="checkbox" name="is_whatsapp" ${current?.is_whatsapp ? 'checked' : ''}/> WhatsApp</label><label class="cyp-field"><span>Estado</span><select class="cyp-select" name="status"><option value="ACTIVE" ${!current || current.status === 'ACTIVE' ? 'selected' : ''}>Activo</option><option value="INACTIVE" ${current?.status === 'INACTIVE' ? 'selected' : ''}>Inactivo</option><option value="REVOKED" ${current?.status === 'REVOKED' ? 'selected' : ''}>Revocado</option></select></label></div>
    `, 'Guardar contacto', async (data) => {
      await rpc(client, 'customer_save_contact', { p_party_id: detail!.party.id, p_business_unit_id: businessUnitId, p_contact_id: current?.id ?? null, p_contact_type: String(data.get('contact_type')), p_display_value: String(data.get('display_value') ?? ''), p_label: String(data.get('label') ?? '') || null, p_is_primary: data.get('is_primary') === 'on', p_is_whatsapp: data.get('is_whatsapp') === 'on', p_status: String(data.get('status') ?? 'ACTIVE') })
      toast('Contacto guardado.', 'success')
      await loadDetail(); await loadList()
    })
  }

  function openAddressForm(current: Address | null) {
    if (!detail) return
    openModal(current ? 'Editar dirección' : 'Agregar dirección', `
      <div class="customer-form-grid"><label class="cyp-field"><span>Tipo *</span><input class="cyp-input" name="address_type" value="${escapeHtml(current?.address_type ?? 'PRIMARY')}" /></label><label class="cyp-field"><span>Etiqueta</span><input class="cyp-input" name="label" value="${escapeHtml(current?.label ?? '')}" placeholder="Casa, Oficina…" /></label><label class="cyp-field cyp-field--full"><span>Dirección *</span><input class="cyp-input" name="line1" value="${escapeHtml(current?.line1 ?? '')}" /></label><label class="cyp-field cyp-field--full"><span>Complemento</span><input class="cyp-input" name="line2" value="${escapeHtml(current?.line2 ?? '')}" /></label><label class="cyp-field"><span>Sector</span><input class="cyp-input" name="sector" value="${escapeHtml(current?.sector ?? '')}" /></label><label class="cyp-field"><span>Ciudad</span><input class="cyp-input" name="city" value="${escapeHtml(current?.city ?? '')}" /></label><label class="cyp-field"><span>Provincia / Región</span><input class="cyp-input" name="region" value="${escapeHtml(current?.region ?? '')}" /></label><label class="cyp-field"><span>País (ISO-2)</span><input class="cyp-input" maxlength="2" name="country_code" value="${escapeHtml(current?.country_code ?? 'DO')}" /></label><label class="cyp-field"><span>Código postal</span><input class="cyp-input" name="postal_code" value="${escapeHtml(current?.postal_code ?? '')}" /></label><label class="customer-check"><input type="checkbox" name="is_primary" ${current?.is_primary ? 'checked' : ''}/> Principal</label><label class="cyp-field"><span>Estado</span><select class="cyp-select" name="status"><option value="ACTIVE" ${!current || current.status === 'ACTIVE' ? 'selected' : ''}>Activa</option><option value="INACTIVE" ${current?.status === 'INACTIVE' ? 'selected' : ''}>Inactiva</option></select></label></div>
    `, 'Guardar dirección', async (data) => {
      await rpc(client, 'customer_save_address', { p_party_id: detail!.party.id, p_business_unit_id: businessUnitId, p_address_id: current?.id ?? null, p_address_type: String(data.get('address_type') ?? 'PRIMARY'), p_label: String(data.get('label') ?? '') || null, p_line1: String(data.get('line1') ?? ''), p_line2: String(data.get('line2') ?? '') || null, p_sector: String(data.get('sector') ?? '') || null, p_city: String(data.get('city') ?? '') || null, p_region: String(data.get('region') ?? '') || null, p_country_code: String(data.get('country_code') ?? 'DO'), p_postal_code: String(data.get('postal_code') ?? '') || null, p_is_primary: data.get('is_primary') === 'on', p_status: String(data.get('status') ?? 'ACTIVE') })
      toast('Dirección guardada.', 'success')
      await loadDetail()
    })
  }

  let searchTimer = 0
  queryNode.addEventListener('input', () => { window.clearTimeout(searchTimer); searchTimer = window.setTimeout(() => void loadList(), 250) })
  typeNode.addEventListener('change', () => void loadList())
  statusNode.addEventListener('change', () => void loadList())
  unitNode.addEventListener('change', async () => { businessUnitId = unitNode.value; selectedPartyId = null; detail = null; detailNode.innerHTML = '<div class="customer-empty-detail"><strong>Selecciona un cliente</strong><span>Consulta datos generales, contactos y direcciones.</span></div>'; await loadList() })
  root.querySelector('#customer-new')?.addEventListener('click', () => openCustomerForm())

  await loadList()
}
