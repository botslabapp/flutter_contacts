import {
  AbilityAware,
  AbilityPluginBinding,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';
import { common, Want } from '@kit.AbilityKit';
import { contact } from '@kit.ContactsKit';

const TAG = 'ContactsServicePlugin';
const CHANNEL = 'github.com/clovisnicolas/flutter_contacts';
const FORM_OPERATION_CANCELED = 1;
const FORM_COULD_NOT_BE_OPEN = 2;

const PHONE_LABELS: Array<string> = [
  'custom', 'home', 'mobile', 'work', 'fax work', 'fax home', 'pager', 'other',
  'callback', 'car', 'company', 'isdn', 'main', 'fax other', 'radio', 'telex',
  'tty ttd', 'work mobile', 'work pager', 'assistant', 'mms'
];
const EMAIL_LABELS: Array<string> = ['custom', 'home', 'work', 'other'];
const ADDRESS_LABELS: Array<string> = ['custom', 'home', 'work', 'other'];

/**
 * HarmonyOS implementation of contacts_service (0.6.5) MethodChannel API.
 * Android / iOS native code is unchanged. Picker uses selectContacts() and
 * does not require READ_CONTACTS in the host module.json5.
 */
export default class ContactsServicePlugin implements FlutterPlugin, MethodCallHandler, AbilityAware {
  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;

  getUniqueClassName(): string {
    return TAG;
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    this.context = binding.getAbility().context;
  }

  onDetachedFromAbility(): void {
    this.context = null;
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
    }
    this.channel = null;
  }

  async onMethodCall(call: MethodCall, result: MethodResult): Promise<void> {
    switch (call.method) {
      case 'openDeviceContactPicker':
        await this.openDeviceContactPicker(result);
        break;
      case 'getContacts':
        await this.queryAndReturn(this.argString(call.args, 'query'), false, '', result);
        break;
      case 'getContactsForPhone':
        await this.queryAndReturn('', true, this.argString(call.args, 'phone'), result);
        break;
      case 'getContactsForEmail':
        await this.queryAndReturn('', false, this.argString(call.args, 'email'), result);
        break;
      case 'getAvatar':
        result.success(null);
        break;
      case 'addContact':
        await this.addContact(call.args, result);
        break;
      case 'deleteContact':
        await this.deleteContact(call.args, result);
        break;
      case 'updateContact':
        await this.updateContact(call.args, result);
        break;
      case 'openContactForm':
        await this.openContactsApp('page_flag_save_contact', result);
        break;
      case 'openExistingContact':
        await this.openExistingContact(call.args, result);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  /**
   * System contact picker. selectContacts() is user-grant; no READ_CONTACTS.
   * Returns a contacts_service Contact map, matching iOS picker behavior.
   */
  private async openDeviceContactPicker(result: MethodResult): Promise<void> {
    try {
      const chooseData: Array<contact.Contact> = await contact.selectContacts({ isMultiSelect: false });
      if (!chooseData || chooseData.length === 0) {
        result.success(FORM_OPERATION_CANCELED);
        return;
      }
      result.success(this.mapContact(chooseData[0]));
    } catch (e) {
      result.success(FORM_OPERATION_CANCELED);
    }
  }

  /**
   * Full contact list via queryContacts(). Requires READ_CONTACTS (system_basic).
   * Without that permission this returns an empty list instead of crashing.
   */
  private async queryAndReturn(nameQuery: string, phoneMode: boolean, matchValue: string,
    result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.success([]);
      return;
    }
    try {
      let data: Array<contact.Contact> = await contact.queryContacts(this.context);
      const mapped: Array<Map<string, Object | null>> = [];
      for (let i = 0; i < data.length; i++) {
        const item: contact.Contact = data[i];
        if (!this.matchesQuery(item, nameQuery, phoneMode, matchValue)) {
          continue;
        }
        mapped.push(this.mapContact(item));
      }
      result.success(mapped);
    } catch (e) {
      result.success([]);
    }
  }

  private matchesQuery(item: contact.Contact, nameQuery: string, phoneMode: boolean, matchValue: string): boolean {
    if (phoneMode) {
      if (matchValue.length === 0) {
        return false;
      }
      const phones = item.phoneNumbers;
      if (phones === undefined) {
        return false;
      }
      for (let i = 0; i < phones.length; i++) {
        const number: string = phones[i].phoneNumber ?? '';
        if (number.indexOf(matchValue) >= 0) {
          return true;
        }
      }
      return false;
    }
    if (matchValue.length > 0) {
      const emails = item.emails;
      if (emails === undefined) {
        return false;
      }
      for (let i = 0; i < emails.length; i++) {
        const email: string = emails[i].email ?? '';
        if (email.indexOf(matchValue) >= 0) {
          return true;
        }
      }
      return false;
    }
    if (nameQuery.length === 0) {
      return true;
    }
    const fullName: string = item.name?.fullName ?? '';
    const givenName: string = item.name?.givenName ?? '';
    return fullName.indexOf(nameQuery) >= 0 || givenName.indexOf(nameQuery) >= 0;
  }

  private async addContact(args: Object, result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.error('add_failed', 'Failed to add the contact', null);
      return;
    }
    try {
      await contact.addContact(this.context, this.toSystemContact(args));
      result.success(null);
    } catch (e) {
      result.error('add_failed', 'Failed to add the contact', null);
    }
  }

  private async deleteContact(args: Object, result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.error('delete_failed', 'Failed to delete the contact, make sure it has a valid identifier', null);
      return;
    }
    const identifier: string = this.argString(args, 'identifier');
    if (identifier.length === 0) {
      result.error('delete_failed', 'Failed to delete the contact, make sure it has a valid identifier', null);
      return;
    }
    try {
      await contact.deleteContact(this.context, identifier);
      result.success(null);
    } catch (e) {
      result.error('delete_failed', 'Failed to delete the contact, make sure it has a valid identifier', null);
    }
  }

  private async updateContact(args: Object, result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.error('update_failed', 'Failed to update the contact, make sure it has a valid identifier', null);
      return;
    }
    try {
      const systemContact: contact.Contact = this.toSystemContact(args);
      const identifier: string = this.argString(args, 'identifier');
      if (identifier.length > 0) {
        systemContact.id = parseInt(identifier);
      }
      await contact.updateContact(this.context, systemContact);
      result.success(null);
    } catch (e) {
      result.error('update_failed', 'Failed to update the contact, make sure it has a valid identifier', null);
    }
  }

  private async openContactsApp(pageFlag: string, result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.success(FORM_COULD_NOT_BE_OPEN);
      return;
    }
    try {
      const want: Want = {
        bundleName: 'com.ohos.contacts',
        abilityName: 'com.ohos.contacts.MainAbility',
        parameters: {
          pageFlag: pageFlag
        }
      };
      await this.context.startAbilityForResult(want);
      result.success(FORM_OPERATION_CANCELED);
    } catch (e) {
      result.success(FORM_COULD_NOT_BE_OPEN);
    }
  }

  private async openExistingContact(args: Object, result: MethodResult): Promise<void> {
    if (this.context === null) {
      result.success(FORM_COULD_NOT_BE_OPEN);
      return;
    }
    const nested: Object | undefined = this.argObject(args, 'contact');
    const identifier: string = nested !== undefined ? this.argString(nested, 'identifier') : '';
    try {
      const want: Want = {
        bundleName: 'com.ohos.contacts',
        abilityName: 'com.ohos.contacts.MainAbility',
        parameters: {
          pageFlag: 'page_flag_contact_details',
          contactId: identifier
        }
      };
      await this.context.startAbilityForResult(want);
      result.success(FORM_OPERATION_CANCELED);
    } catch (e) {
      result.success(FORM_COULD_NOT_BE_OPEN);
    }
  }

  private mapContact(raw: contact.Contact): Map<string, Object | null> {
    const mapped: Map<string, Object | null> = new Map();
    const identifier: string = raw.id !== undefined && raw.id !== null ? raw.id.toString() : (raw.key ?? '');
    const givenName: string = raw.name?.givenName ?? '';
    const familyName: string = raw.name?.familyName ?? '';
    const displayName: string = raw.name?.fullName ?? givenName;
    mapped.set('identifier', identifier);
    mapped.set('displayName', displayName);
    mapped.set('givenName', givenName);
    mapped.set('middleName', raw.name?.middleName ?? '');
    mapped.set('familyName', familyName);
    mapped.set('prefix', raw.name?.namePrefix ?? '');
    mapped.set('suffix', raw.name?.nameSuffix ?? '');
    mapped.set('company', raw.organization?.name ?? '');
    mapped.set('jobTitle', raw.organization?.title ?? '');
    mapped.set('androidAccountType', null);
    mapped.set('androidAccountName', null);
    mapped.set('avatar', null);
    mapped.set('birthday', this.birthdayOf(raw));
    mapped.set('emails', this.mapEmails(raw.emails));
    mapped.set('phones', this.mapPhones(raw.phoneNumbers));
    mapped.set('postalAddresses', this.mapAddresses(raw.postalAddresses));
    return mapped;
  }

  private mapPhones(items: Array<contact.PhoneNumber> | undefined): Array<Map<string, string>> {
    const phones: Array<Map<string, string>> = [];
    if (items === undefined) {
      return phones;
    }
    for (let i = 0; i < items.length; i++) {
      const item: contact.PhoneNumber = items[i];
      const phone: Map<string, string> = new Map();
      phone.set('label', this.labelOf(PHONE_LABELS, item.labelId, item.labelName));
      phone.set('value', item.phoneNumber ?? '');
      phones.push(phone);
    }
    return phones;
  }

  private mapEmails(items: Array<contact.Email> | undefined): Array<Map<string, string>> {
    const emails: Array<Map<string, string>> = [];
    if (items === undefined) {
      return emails;
    }
    for (let i = 0; i < items.length; i++) {
      const item: contact.Email = items[i];
      const email: Map<string, string> = new Map();
      email.set('label', this.labelOf(EMAIL_LABELS, item.labelId, item.labelName));
      email.set('value', item.email ?? '');
      emails.push(email);
    }
    return emails;
  }

  private mapAddresses(items: Array<contact.PostalAddress> | undefined): Array<Map<string, string>> {
    const addresses: Array<Map<string, string>> = [];
    if (items === undefined) {
      return addresses;
    }
    for (let i = 0; i < items.length; i++) {
      const item: contact.PostalAddress = items[i];
      const address: Map<string, string> = new Map();
      address.set('label', this.labelOf(ADDRESS_LABELS, item.labelId, item.labelName));
      address.set('street', item.street ?? '');
      address.set('city', item.city ?? '');
      address.set('postcode', item.postcode ?? '');
      address.set('region', item.region ?? '');
      address.set('country', item.country ?? '');
      addresses.push(address);
    }
    return addresses;
  }

  private birthdayOf(raw: contact.Contact): string | null {
    const events = raw.events;
    if (events === undefined) {
      return null;
    }
    for (let i = 0; i < events.length; i++) {
      const item: contact.Event = events[i];
      if (item.labelId === 3 || item.labelName === 'birthday') {
        return item.eventDate ?? null;
      }
    }
    return null;
  }

  private labelOf(labels: Array<string>, labelId: number | undefined, labelName: string | undefined): string {
    if (labelId === undefined || labelId === 0) {
      return labelName !== undefined && labelName.length > 0 ? labelName : 'other';
    }
    if (labelId >= 0 && labelId < labels.length) {
      return labels[labelId];
    }
    return 'other';
  }

  private toSystemContact(args: Object): contact.Contact {
    const givenName: string = this.argString(args, 'givenName');
    const familyName: string = this.argString(args, 'familyName');
    const displayName: string = this.argString(args, 'displayName');
    const systemContact: contact.Contact = {
      name: {
        givenName: givenName,
        familyName: familyName,
        fullName: displayName.length > 0 ? displayName : `${givenName} ${familyName}`.trim(),
        middleName: this.argString(args, 'middleName'),
        namePrefix: this.argString(args, 'prefix'),
        nameSuffix: this.argString(args, 'suffix')
      },
      organization: {
        name: this.argString(args, 'company'),
        title: this.argString(args, 'jobTitle')
      },
      phoneNumbers: this.readPhoneItems(args),
      emails: this.readEmailItems(args)
    };
    return systemContact;
  }

  private readPhoneItems(args: Object): Array<contact.PhoneNumber> {
    const phones: Array<contact.PhoneNumber> = [];
    const list: Array<Object> = this.argArray(args, 'phones');
    for (let i = 0; i < list.length; i++) {
      const phone: contact.PhoneNumber = new contact.PhoneNumber();
      phone.phoneNumber = this.argString(list[i], 'value');
      phone.labelName = this.argString(list[i], 'label');
      phones.push(phone);
    }
    return phones;
  }

  private readEmailItems(args: Object): Array<contact.Email> {
    const emails: Array<contact.Email> = [];
    const list: Array<Object> = this.argArray(args, 'emails');
    for (let i = 0; i < list.length; i++) {
      const email: contact.Email = new contact.Email();
      email.email = this.argString(list[i], 'value');
      email.labelName = this.argString(list[i], 'label');
      emails.push(email);
    }
    return emails;
  }

  private argString(args: Object, key: string): string {
    const value: Object | undefined = this.argValue(args, key);
    return typeof value === 'string' ? value : '';
  }

  private argObject(args: Object, key: string): Object | undefined {
    return this.argValue(args, key);
  }

  private argArray(args: Object, key: string): Array<Object> {
    const value: Object | undefined = this.argValue(args, key);
    if (value instanceof Array) {
      return value as Array<Object>;
    }
    return [];
  }

  private argValue(args: Object, key: string): Object | undefined {
    if (args instanceof Map) {
      return (args as Map<string, Object>).get(key);
    }
    return undefined;
  }
}
