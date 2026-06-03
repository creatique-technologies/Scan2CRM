// businessCardScanner.js
import { LightningElement, track } from 'lwc';
import LightningConfirm from 'lightning/confirm';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

import BcsImagePreviewModal from 'c/bcsImagePreviewModal';

import extractBusinessCard    from '@salesforce/apex/BCS_Controller.extractBusinessCard';
import findContactDuplicates  from '@salesforce/apex/BCS_Controller.findContactDuplicates';
import saveLead               from '@salesforce/apex/BCS_Controller.saveLead';
import saveContact            from '@salesforce/apex/BCS_Controller.saveContact';
import getPicklistConfig      from '@salesforce/apex/BCS_Controller.getPicklistConfig';
import getStateOptions        from '@salesforce/apex/BCS_Controller.getStateOptions';
import searchAccounts         from '@salesforce/apex/BCS_Controller.searchAccounts';
import getScanUsage           from '@salesforce/apex/BCS_Controller.getScanUsage';
import getLeadRecordTypes     from '@salesforce/apex/BCS_Controller.getLeadRecordTypes';

export default class BusinessCardScanner extends NavigationMixin(LightningElement) {

  // ---------- UI State ----------
  @track dto;
  @track duplicates = [];
  isProcessing = false;

  // Full-size normalized JPEG dataUrls
  frontDataUrl;
  backDataUrl;

  // Thumbnails
  @track frontThumbUrl;
  @track backThumbUrl;

  // Combined (for Apex callout)
  combinedDataUrl;
  @track combinedThumbUrl;
  combinedBase64;

  // ---------- Picklist support ----------
  @track picklistEnabled  = false;
  @track countryOptions   = [];   // [{label, value}] from Salesforce schema
  @track stateOptions     = [];   // filtered for selected country
  allStateOptions         = [];   // full list loaded once

  // ---------- Extra phones ----------
  @track extraPhones = [];  // [{id, number, assignTo}]

  // ---------- Freemium quota ----------
  @track scanUsed  = 0;
  @track scanLimit = -1;  // -1 = unlimited; overwritten on load

  // ---------- Lead Record Types ----------
  @track leadRecordTypeOptions = [];
  @track selectedRecordTypeId  = '';

  // ---------- Account lookup (Contact only) ----------
  @track accountOptions      = [];    // [{label, value}] from SOQL
  @track accountDropdownOpen = false;
  @track selectedAccountId   = null;
  @track selectedAccountName = '';
  @track accountSearchTerm   = '';
  @track isSearchingAccount  = false;
  _accountSearchTimer = null;

  // ---------- Tuning knobs ----------
  NORMALIZE_MAX_WIDTH        = 2000;
  NORMALIZE_JPEG_QUALITY     = 0.85;
  COMBINE_MAX_WIDTH          = 1400;
  COMBINE_JPEG_QUALITY_START = 0.78;
  THUMB_MAX_WIDTH_SMALL      = 160;
  THUMB_MAX_WIDTH_COMBINED   = 520;
  COMBINED_MAX_BYTES         = 1_200_000;
  MIN_JPEG_QUALITY           = 0.45;

  // ---------- Computed ----------
  get combineDisabled() {
    return !(this.frontDataUrl || this.backDataUrl);
  }

  get hasUpload() {
    return !!(this.frontDataUrl || this.backDataUrl);
  }

  get hasExtraPhones() {
    return this.extraPhones && this.extraPhones.length > 0;
  }

  get phoneAssignOptions() {
    return [
      { label: 'Phone',  value: 'phone'  },
      { label: 'Mobile', value: 'mobile' },
      { label: 'Fax',    value: 'fax'    },
      { label: 'Skip',   value: 'skip'   }
    ];
  }

  get noAccountResults() {
    return !this.isSearchingAccount && this.accountDropdownOpen && this.accountOptions.length === 0;
  }

  get isPremium()       { return this.scanLimit <= 0; }
  get isLimitReached()  { return !this.isPremium && this.scanUsed >= this.scanLimit; }
  get scansRemaining()  { return Math.max(0, this.scanLimit - this.scanUsed); }
  get showUsageBanner() { return !this.isPremium; }
  get usageWarning()    { return !this.isPremium && this.scansRemaining <= 2 && !this.isLimitReached; }
  get processDisabled() { return this.combineDisabled || this.isLimitReached; }
  get quotaBannerClass(){ return 'quotaBanner' + (this.usageWarning ? ' quotaBanner--warning' : ''); }

  // ---------- Lifecycle ----------
  async connectedCallback() {
    await Promise.all([
      this._loadPicklistConfig(),
      this._refreshScanUsage(),
      this._loadLeadRecordTypes()
    ]);
  }

  async _loadLeadRecordTypes() {
    try {
      const types = await getLeadRecordTypes();
      this.leadRecordTypeOptions = types || [];
      // Default to record type named "Lead"; fall back to first available
      const leadType = this.leadRecordTypeOptions.find(t => t.label === 'Lead');
      this.selectedRecordTypeId = leadType
        ? leadType.value
        : (this.leadRecordTypeOptions[0]?.value || '');
    } catch (err) {
      // Non-critical — record type field simply won't show if empty
    }
  }

  async _loadPicklistConfig() {
    try {
      const config = await getPicklistConfig();
      this.picklistEnabled = !!config.enabled;
      if (this.picklistEnabled) {
        this.countryOptions = (config.countries || []).map(c => ({ label: c.label, value: c.value }));
      }
    } catch (err) {
      // Silently fall back — picklist comboboxes simply won't show
    }
  }

  async _refreshScanUsage() {
    try {
      const usage = await getScanUsage();
      this.scanUsed  = usage.used  ?? 0;
      this.scanLimit = usage.limit ?? 10;
    } catch (err) {
      // Non-critical — quota display degrades gracefully
    }
  }

  // ---------- Upload Handlers ----------
  async handleFrontChange(e) {
    const file = e.target.files?.[0];
    if (!file) return;
    this.resetAfterNewUpload();
    try {
      const original = await this.readAsDataURL(file);
      this.frontDataUrl = await this.normalizeToJpegDataUrl(original, this.NORMALIZE_MAX_WIDTH, this.NORMALIZE_JPEG_QUALITY);
      this.frontThumbUrl = await this.makeThumbnail(this.frontDataUrl, this.THUMB_MAX_WIDTH_SMALL, 0.75);
    } catch (err) {
      this.toast('Error', this.normalizeError(err), 'error');
    }
  }

  async handleBackChange(e) {
    const file = e.target.files?.[0];
    if (!file) return;
    this.resetAfterNewUpload();
    try {
      const original = await this.readAsDataURL(file);
      this.backDataUrl = await this.normalizeToJpegDataUrl(original, this.NORMALIZE_MAX_WIDTH, this.NORMALIZE_JPEG_QUALITY);
      this.backThumbUrl = await this.makeThumbnail(this.backDataUrl, this.THUMB_MAX_WIDTH_SMALL, 0.75);
    } catch (err) {
      this.toast('Error', this.normalizeError(err), 'error');
    }
  }

  async handleReset() {
    const confirmed = await LightningConfirm.open({
      label: 'Reset uploads?',
      message: 'This will clear all uploaded images and extracted data. Continue?',
      variant: 'header'
    });
    if (confirmed) this.resetToInitialState();
  }

  resetAfterNewUpload() {
    this.dto         = null;
    this.duplicates  = [];
    this.extraPhones = [];
    this.combinedDataUrl  = null;
    this.combinedThumbUrl = null;
    this.combinedBase64   = null;
    this._resetAccountLookup();
  }

  _resetAccountLookup() {
    this.accountOptions      = [];
    this.accountDropdownOpen = false;
    this.selectedAccountId   = null;
    this.selectedAccountName = '';
    this.accountSearchTerm   = '';
    this.isSearchingAccount  = false;
  }

  // ---------- Combine ----------
  async combineAndPreview() {
    if (this.combineDisabled) {
      this.toast('Missing', 'Please upload at least one card image.', 'warning');
      return;
    }

    try {
      let quality = this.COMBINE_JPEG_QUALITY_START;
      let combined;

      if (this.frontDataUrl && this.backDataUrl) {
        // Both images: stack vertically, recompress until under size limit
        while (true) {
          combined = await this.combineTwoImagesToJpeg(
            this.frontDataUrl, this.backDataUrl, this.COMBINE_MAX_WIDTH, quality
          );
          const bytes = this.base64BytesFromDataUrl(combined.dataUrl);
          if (bytes <= this.COMBINED_MAX_BYTES || quality <= this.MIN_JPEG_QUALITY) break;
          quality = Math.max(this.MIN_JPEG_QUALITY, quality - 0.08);
        }
      } else {
        // Single image: normalize and recompress until under size limit
        const singleDataUrl = this.frontDataUrl || this.backDataUrl;
        let dataUrl = await this.normalizeToJpegDataUrl(singleDataUrl, this.COMBINE_MAX_WIDTH, quality);
        while (true) {
          const bytes = this.base64BytesFromDataUrl(dataUrl);
          if (bytes <= this.COMBINED_MAX_BYTES || quality <= this.MIN_JPEG_QUALITY) break;
          quality = Math.max(this.MIN_JPEG_QUALITY, quality - 0.08);
          dataUrl = await this.normalizeToJpegDataUrl(singleDataUrl, this.COMBINE_MAX_WIDTH, quality);
        }
        combined = { dataUrl, base64: dataUrl.split(',')[1] };
      }

      this.combinedDataUrl  = combined.dataUrl;
      this.combinedBase64   = combined.base64;
    } catch (err) {
      this.toast('Error', this.normalizeError(err), 'error');
    }
  }

  // ---------- Confirm + AI ----------
  async confirmAndProcess() {
    await this.combineAndPreview();
    if (!this.combinedBase64) return;

    this.isProcessing = true;
    this.dto          = null;
    this.duplicates   = [];
    this.extraPhones  = [];

    try {
      const result = await extractBusinessCard({ base64Image: this.combinedBase64, mimeType: 'image/jpeg' });
      await this._applyExtractionResult(result);
      await this._refreshScanUsage();  // update banner count
      this.toast('Success', 'Extraction complete. Please review and save.', 'success');
    } catch (err) {
      const msg = this.normalizeError(err);
      if (msg.startsWith('SCAN_LIMIT_REACHED')) {
        await this._refreshScanUsage();
        // Banner already shows the upgrade prompt — no extra toast needed
      } else if (msg.includes(' 429') || msg.toLowerCase().includes('rate limit')) {
        this.toast('AI Busy / Quota',
          'OpenAI returned 429 (rate limit / quota). Please try again in 30–60 seconds, or check your OpenAI billing/limits.',
          'warning');
      } else {
        this.toast('Error', msg, 'error');
      }
    } finally {
      this.isProcessing = false;
    }
  }

  // ---------- Apply extraction result (with picklist auto-mapping) ----------
  async _applyExtractionResult(result) {
    let dto = { ...result, confidence: this.safeNumber(result?.confidence) };

    if (this.picklistEnabled) {
      // Ensure country options are loaded (in case connectedCallback is still in flight)
      if (!this.countryOptions.length) {
        try {
          const config = await getPicklistConfig();
          this.countryOptions = (config.countries || []).map(c => ({ label: c.label, value: c.value }));
        } catch (e) { /* ignore */ }
      }

      // Auto-map extracted country text → picklist code
      const countryCode = this._fuzzyMatch(dto.country, this.countryOptions);
      dto = { ...dto, countryCode: countryCode || '' };

      // Load states lazily (only once)
      if (!this.allStateOptions.length) {
        try {
          const states = await getStateOptions();
          this.allStateOptions = states.map(s => ({ label: s.label, value: s.value }));
        } catch (e) { /* ignore */ }
      }
      this.stateOptions = this._filterStatesByCountry(countryCode);

      // Auto-map extracted state text → picklist code
      const stateCode = this._fuzzyMatch(dto.state, this.stateOptions);
      dto = { ...dto, stateCode: stateCode || '' };
    }

    this.dto = dto;

    // Populate extra phones panel
    this.extraPhones = (dto.extraPhones || [])
      .filter(n => n && String(n).trim())
      .map((num, i) => ({ id: String(i), number: String(num).trim(), assignTo: 'skip' }));

    // Auto-search account by extracted company name
    this._resetAccountLookup();
    if (dto.company && dto.company.trim().length >= 2) {
      this.accountSearchTerm = dto.company.trim();
      this._runAccountSearch(dto.company.trim(), true); // auto-search: suppress "No accounts found" popup
    }
  }

  // ---------- Account lookup helpers ----------
  async _runAccountSearch(term, autoSearch = false) {
    this.isSearchingAccount  = true;
    this.accountDropdownOpen = false;
    try {
      const results = await searchAccounts({ searchTerm: term });
      this.accountOptions = results || [];
      if (this.accountOptions.length === 1) {
        // Auto-select the only match
        this.selectedAccountId   = this.accountOptions[0].value;
        this.selectedAccountName = this.accountOptions[0].label;
        this.accountDropdownOpen = false;
      } else if (this.accountOptions.length > 0) {
        // Multiple results — open dropdown so user can pick
        this.accountDropdownOpen = true;
      } else {
        // No results — only show "No accounts found" when user typed manually
        this.accountDropdownOpen = !autoSearch;
      }
    } catch (e) {
      this.accountOptions      = [];
      this.accountDropdownOpen = !autoSearch;
    } finally {
      this.isSearchingAccount = false;
    }
  }

  handleAccountSearch(e) {
    this.accountSearchTerm = e.target.value;
    clearTimeout(this._accountSearchTimer);
    if (!this.accountSearchTerm || this.accountSearchTerm.trim().length < 2) {
      this.accountOptions      = [];
      this.accountDropdownOpen = false;
      return;
    }
    // Debounce 400 ms
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    this._accountSearchTimer = setTimeout(() => {
      this._runAccountSearch(this.accountSearchTerm.trim());
    }, 400);
  }

  handleAccountFocus() {
    if (this.accountOptions.length > 0) {
      this.accountDropdownOpen = true;
    }
  }

  handleAccountBlur() {
    // Delay so mousedown on dropdown item fires first
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    setTimeout(() => { this.accountDropdownOpen = false; }, 200);
  }

  handleAccountOptionMouseDown(e) {
    // preventDefault keeps focus on input so blur doesn't fire prematurely
    e.preventDefault();
    const id   = e.currentTarget.dataset.id;
    const name = e.currentTarget.dataset.name;
    this.selectedAccountId   = id;
    this.selectedAccountName = name;
    this.accountDropdownOpen = false;
    this.accountSearchTerm   = '';
    this.accountOptions      = [];
  }

  handleAccountClear() {
    this._resetAccountLookup();
  }

  // ---------- Record Type ----------
  handleRecordTypeChange(e) {
    this.selectedRecordTypeId = e.detail.value;
  }

  // ---------- Picklist helpers ----------
  _fuzzyMatch(text, options) {
    if (!text || !options || !options.length) return null;
    const norm = s => String(s).trim().toLowerCase().replace(/[^a-z0-9]/g, '');
    const target = norm(text);
    // 1. Exact label or value match
    let hit = options.find(o => norm(o.label) === target || norm(o.value) === target);
    if (hit) return hit.value;
    // 2. Starts-with match on label
    hit = options.find(o => norm(o.label).startsWith(target) || target.startsWith(norm(o.label)));
    return hit ? hit.value : null;
  }

  _filterStatesByCountry(countryCode) {
    if (!countryCode || !this.allStateOptions.length) return this.allStateOptions;
    // ISO 3166-2 state codes are often in "CC-SS" format (e.g. "US-CA", "IN-MH").
    // If they follow this pattern, filter by country prefix.
    const hasPrefixFormat = this.allStateOptions.some(o => o.value.includes('-'));
    if (hasPrefixFormat) {
      const filtered = this.allStateOptions.filter(o => o.value.startsWith(countryCode + '-'));
      return filtered.length ? filtered : this.allStateOptions;
    }
    return this.allStateOptions;
  }

  // ---------- Country / State change handlers ----------
  handleCountryChange(e) {
    const code = e.detail.value;
    this.dto = { ...this.dto, countryCode: code };
    this.stateOptions = this._filterStatesByCountry(code);
    // Clear state selection if it no longer belongs to the new country
    if (this.dto.stateCode && !this.stateOptions.find(o => o.value === this.dto.stateCode)) {
      this.dto = { ...this.dto, stateCode: '' };
    }
  }

  handleStateChange(e) {
    const stateCode = e.detail.value;
    const updates = { stateCode };

    // ISO 3166-2 state codes are in "CC-SS" format (e.g. "US-CA", "IN-MH").
    // If the selected state carries a country prefix, auto-select that country.
    if (stateCode && stateCode.includes('-')) {
      const countryPrefix = stateCode.split('-')[0];
      const countryMatch = this.countryOptions.find(o => o.value === countryPrefix);
      if (countryMatch) {
        updates.countryCode = countryPrefix;
        this.stateOptions = this._filterStatesByCountry(countryPrefix);
      }
    }

    this.dto = { ...this.dto, ...updates };
  }

  // ---------- Extra phones ----------
  handleExtraPhoneAssign(e) {
    const idx     = parseInt(e.target.dataset.idx, 10);
    const assignTo = e.detail.value;
    this.extraPhones = this.extraPhones.map((ep, i) =>
      i === idx ? { ...ep, assignTo } : ep
    );
    // Write assigned number into the dto field (replaces existing value)
    if (assignTo !== 'skip') {
      this.dto = { ...this.dto, [assignTo]: this.extraPhones[idx].number };
    }
  }

  // ---------- Modal Preview ----------
  async openFrontPreview() {
    if (!this.frontDataUrl) return;
    await BcsImagePreviewModal.open({ size: 'large', label: 'Preview', header: 'Front Preview', imageUrl: this.frontDataUrl });
  }

  async openBackPreview() {
    if (!this.backDataUrl) return;
    await BcsImagePreviewModal.open({ size: 'large', label: 'Preview', header: 'Back Preview', imageUrl: this.backDataUrl });
  }

  async openCombinedPreview() {
    if (!this.combinedDataUrl) return;
    await BcsImagePreviewModal.open({ size: 'large', label: 'Preview', header: 'Combined Preview', imageUrl: this.combinedDataUrl });
  }

  // ---------- Form field edits ----------
  onField(e) {
    const label = e.target.label;
    const value = e.target.value;

    const map = {
      'Full Name'    : 'fullName',
      'First Name'   : 'firstName',
      'Last Name'    : 'lastName',
      Title          : 'title',
      Company        : 'company',
      Email          : 'email',
      Phone          : 'phone',
      Mobile         : 'mobile',
      Fax            : 'fax',
      Website        : 'website',
      Street         : 'street',
      Address        : 'street',
      City           : 'city',
      State          : 'state',
      'Postal Code'  : 'postalCode',
      'ZIP/PIN Code' : 'postalCode',
      Country        : 'country',
      'Raw Text'     : 'rawText'
    };

    const key = map[label];
    if (!key) return;
    this.dto = { ...(this.dto || {}), [key]: value };
  }

  // ---------- Validation ----------
  _hasName() {
    const d = this.dto || {};
    return !!(d.firstName?.trim() || d.lastName?.trim() || d.fullName?.trim());
  }

  _hasCompany() {
    return !!this.dto?.company?.trim();
  }

  // ---------- Save Lead ----------
  async saveAsLead() {
    if (!this.dto) {
      this.toast('Missing', 'No extracted data to save.', 'warning');
      return;
    }
    if (!this._hasName() && !this._hasCompany()) {
      this.toast('Required Fields Missing', 'Please enter at least a name (First or Last) or a Company before saving as Lead.', 'warning');
      return;
    }
    try {
      const fileName = `BusinessCard_${new Date().toISOString().slice(0, 10)}.jpg`;
      const id = await saveLead({
        dtoJson: JSON.stringify(this.dto),
        combinedBase64: this.combinedBase64,
        fileName,
        recordTypeId: this.selectedRecordTypeId || null
      });
      this.showSuccessToastWithLink(id, 'Lead');
      this.resetToInitialState();
    } catch (err) {
      this.toast('Error', this.normalizeError(err), 'error');
    }
  }

  // ---------- Save Contact ----------
  async saveAsContact() {
    if (!this.dto) {
      this.toast('Missing', 'No extracted data to save.', 'warning');
      return;
    }
    if (!this._hasName()) {
      this.toast('Required Fields Missing', 'Please enter at least a First Name or Last Name before saving as Contact.', 'warning');
      return;
    }
    try {
      const phone = this.dto.phone || this.dto.mobile || '';
      const dups  = await findContactDuplicates({
        email: this.dto.email || '', phone,
        firstName: this.dto.firstName || '', lastName: this.dto.lastName || ''
      });
      this.duplicates = dups || [];

      if (this.duplicates.length) {
        const ok = await LightningConfirm.open({
          label: 'Possible duplicates found',
          message: 'We found possible matching Contacts. Do you still want to create a new Contact?',
          variant: 'header'
        });
        if (!ok) return;
      }

      const fileName = `BusinessCard_${new Date().toISOString().slice(0, 10)}.jpg`;
      const id = await saveContact({
        dtoJson: JSON.stringify(this.dto),
        accountIdOptional: this.selectedAccountId,
        combinedBase64: this.combinedBase64,
        fileName
      });
      this.showSuccessToastWithLink(id, 'Contact');
      this.resetToInitialState();
      this.duplicates = [];
    } catch (err) {
      this.toast('Error', this.normalizeError(err), 'error');
    }
  }

  showSuccessToastWithLink(recordId, objectName) {
    const recordUrl = `/lightning/r/${objectName}/${recordId}/view`;
    this.dispatchEvent(new ShowToastEvent({
      title: `${objectName} Created`,
      message: 'Record created successfully. {0}',
      messageData: [{ url: recordUrl, label: 'Click here to open' }],
      variant: 'success'
    }));
  }

  // ---------- Image helpers ----------
  async normalizeToJpegDataUrl(originalDataUrl, maxWidth, quality) {
    const img   = await this.loadImage(originalDataUrl);
    const scale = Math.min(1, maxWidth / img.width);
    const w     = Math.max(1, Math.round(img.width  * scale));
    const h     = Math.max(1, Math.round(img.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width  = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, w, h);
    ctx.drawImage(img, 0, 0, w, h);
    return canvas.toDataURL('image/jpeg', quality);
  }

  async makeThumbnail(dataUrl, maxWidth, quality) {
    const img   = await this.loadImage(dataUrl);
    const scale = Math.min(1, maxWidth / img.width);
    const w     = Math.max(1, Math.round(img.width  * scale));
    const h     = Math.max(1, Math.round(img.height * scale));
    const canvas = document.createElement('canvas');
    canvas.width  = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, w, h);
    ctx.drawImage(img, 0, 0, w, h);
    return canvas.toDataURL('image/jpeg', quality);
  }

  async combineTwoImagesToJpeg(frontDataUrl, backDataUrl, maxWidth, quality) {
    const frontImg = await this.loadImage(frontDataUrl);
    const backImg  = await this.loadImage(backDataUrl);
    const targetW  = Math.min(maxWidth, Math.max(frontImg.width, backImg.width));
    const fScale   = targetW / frontImg.width;
    const bScale   = targetW / backImg.width;
    const fW = Math.round(frontImg.width  * fScale), fH = Math.round(frontImg.height * fScale);
    const bW = Math.round(backImg.width   * bScale), bH = Math.round(backImg.height  * bScale);
    const canvas = document.createElement('canvas');
    canvas.width  = targetW;
    canvas.height = fH + bH;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(frontImg, Math.floor((targetW - fW) / 2), 0,  fW, fH);
    ctx.drawImage(backImg,  Math.floor((targetW - bW) / 2), fH, bW, bH);
    const dataUrl = canvas.toDataURL('image/jpeg', quality);
    return { dataUrl, base64: dataUrl.split(',')[1] };
  }

  // ---------- File/Image loading ----------
  readAsDataURL(file) {
    return new Promise((resolve, reject) => {
      const r = new FileReader();
      r.onload  = () => resolve(r.result);
      r.onerror = reject;
      r.readAsDataURL(file);
    });
  }

  loadImage(dataUrl) {
    return new Promise((resolve, reject) => {
      const img    = new Image();
      img.onload   = () => resolve(img);
      img.onerror  = () => reject(new Error(
        'Unsupported image format or corrupted image. Please upload PNG/JPG/JPEG/WebP.'
      ));
      img.src = dataUrl;
    });
  }

  // ---------- Utilities ----------
  base64BytesFromDataUrl(dataUrl) {
    const b64     = (dataUrl || '').split(',')[1] || '';
    const padding = b64.endsWith('==') ? 2 : b64.endsWith('=') ? 1 : 0;
    return Math.floor((b64.length * 3) / 4) - padding;
  }

  safeNumber(v) {
    const n = Number(v);
    return Number.isFinite(n) ? n : 0;
  }

  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }

  normalizeError(e) {
    // AuraHandledException with a real message (our own throws)
    const bodyMsg = e?.body?.message;
    if (bodyMsg && bodyMsg !== 'Script-thrown exception') return bodyMsg;

    // Field-level validation errors (required field missing, format invalid, etc.)
    const fieldErrors = e?.body?.output?.fieldErrors;
    if (fieldErrors) {
      const msgs = Object.values(fieldErrors).flat().map(fe => fe.message).filter(Boolean);
      if (msgs.length) return msgs.join(' | ');
    }

    // General output errors array (duplicate rules, apex errors)
    const outputErrors = e?.body?.output?.errors;
    if (outputErrors?.length) {
      return outputErrors.map(err => err.message || err.errorCode).filter(Boolean).join(' | ');
    }

    // Page-level errors
    const pageErrors = e?.body?.pageErrors;
    if (pageErrors?.length) {
      return pageErrors.map(err => err.message).filter(Boolean).join(' | ');
    }

    return e?.message || bodyMsg || 'An unexpected error occurred.';
  }

  resetToInitialState() {
    this.dto          = null;
    this.duplicates   = [];
    this.isProcessing = false;
    this.extraPhones  = [];

    this.frontDataUrl = null;
    this.backDataUrl  = null;
    this.frontThumbUrl = null;
    this.backThumbUrl  = null;

    this.combinedDataUrl  = null;
    this.combinedThumbUrl = null;
    this.combinedBase64   = null;

    // Reset state options (country options stay cached)
    this.stateOptions = [];
    this._resetAccountLookup();

    // Re-default record type to "Lead"
    const leadType = this.leadRecordTypeOptions.find(t => t.label === 'Lead');
    this.selectedRecordTypeId = leadType
      ? leadType.value
      : (this.leadRecordTypeOptions[0]?.value || '');

    const inputs = this.template.querySelectorAll('lightning-input[type="file"]');
    inputs.forEach(i => i.value = null);
  }
}
